import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import StrandImport
import StrandDesign
import WhoopStore

struct NoopLabReading: Equatable, Identifiable {
    let id: String
    let value: Double

    let day: String
    let takenAt: Int
    let unit: String
    let source: String

    let referenceText: String?

    init(row: LabMarkerRow, value: Double) {
        self.id = row.id
        self.value = value
        self.day = row.day
        self.takenAt = row.takenAt
        self.unit = row.unit
        self.source = row.source
        self.referenceText = row.referenceText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? row.referenceText
            : nil
    }

    var chartDate: Date? { HistoryDateWindow.date(dayKey: day) }

    var dayLabel: String {
        guard let date = Self.dayParser.date(from: day) else { return day }
        return Self.dayLabeller.string(from: date)
    }

    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let dayLabeller: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.setLocalizedDateFormatFromTemplate("d MMMM")
        return f
    }()
}

struct NoopLabWordReading: Identifiable, Equatable {
    let id: String
    let key: String
    let name: String
    let word: String
    let day: String
    let takenAt: Int
    let referenceText: String?

    var isExpected: Bool {
        guard let expected = referenceText else { return true }
        let fold = { (t: String) in t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces) }
        return fold(expected) == fold(word)
    }
}

struct NoopLabMarkerState: Equatable, Identifiable {

    let key: String
    let displayName: String

    let canonicalUnit: String
    let decimals: Int

    let history: [NoopLabReading]

    var id: String { key }
    var latest: NoopLabReading? { history.last }
    var isRecorded: Bool { latest != nil }

    var unit: String { latest?.unit ?? canonicalUnit }

    var referenceText: String? { latest?.referenceText }

    var valueText: String {
        guard let latest else { return "—" }
        return latest.value.formatted(.number.precision(.fractionLength(0...max(0, decimals))))
    }

}

@MainActor
final class NoopLabBook: ObservableObject {

    static let markerKeys: [(key: String, name: String, unit: String, decimals: Int)] = [
        ("haemoglobin", String(localized: "Haemoglobin"), "g/L", 0),
        ("ferritin", String(localized: "Ferritin"), "µg/L", 0),
        ("vitamin_d", "Vitamin D", "nmol/L", 0),
        ("custom_apob", "ApoB", "g/L", 2),
        ("hba1c", "HbA1c", "mmol/mol", 0),
        ("crp", "hs-CRP", "mg/L", 1),
        ("tsh", "TSH", "mIU/L", 1),
        ("alt", "ALT", "U/L", 0),
        ("custom_creatine_kinase", "Creatine kinase", "U/L", 0),
    ]

    @Published private(set) var markers: [NoopLabMarkerState] = []

    @Published private(set) var wordResults: [NoopLabWordReading] = []

    @Published private(set) var hasLoaded = false

    @Published private(set) var unavailable = false

    var recordedCount: Int { markers.filter(\.isRecorded).count }

    var latestReading: NoopLabReading? {
        markers.compactMap(\.latest).max { $0.takenAt < $1.takenAt }
    }
    var latestDayLabel: String? { latestReading?.dayLabel }

    var latestDateLabel: String? {
        guard let latest = latestReading else { return nil }
        return String(localized: "latest \(latest.dayLabel)")
    }

    var sources: [String] {
        Array(Set(markers.flatMap(\.history).map(\.source))).sorted()
    }

    func load(store: WhoopStore?, deviceId: String) async {
        Self.purgeLegacyDisplayMirror()
        guard let store else {
            markers = Self.emptyStates()
            unavailable = true
            hasLoaded = true
            return
        }
        var byKey: [String: [LabMarkerRow]] = [:]
        do {
            for category in [LabMarkerCategory.bloodPanel, .other] {

                for row in try await store.labMarkers(category: category.rawValue) {
                    byKey[Self.canonicalKey(row.markerKey), default: []].append(row)
                }
            }
        } catch is CancellationError {
            return
        } catch {

            if markers.isEmpty { markers = Self.emptyStates() }
            unavailable = true
            hasLoaded = true
            return
        }
        let fixed = Self.markerKeys.map(\.key)
        let catalogOrder = Dictionary(MarkerCatalog.builtIn.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { a, _ in a })
        let others = byKey.keys.filter { !fixed.contains($0) }.sorted { a, b in
            switch (catalogOrder[a], catalogOrder[b]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return Self.name(for: a) < Self.name(for: b)
            }
        }
        wordResults = byKey.flatMap { key, rows in
            rows.compactMap { row -> NoopLabWordReading? in
                guard row.value == nil, let word = row.valueText, !word.isEmpty else { return nil }
                return NoopLabWordReading(id: row.id, key: key, name: Self.name(for: key), word: word,
                                          day: row.day, takenAt: row.takenAt, referenceText: row.referenceText)
            }
        }.sorted { $0.takenAt < $1.takenAt }
        markers = (fixed + others).map { key in

            let readings = (byKey[key] ?? [])
                .sorted { $0.takenAt < $1.takenAt }
                .compactMap { row in row.value.map { NoopLabReading(row: row, value: $0) } }
            let fixedEntry = Self.markerKeys.first { $0.key == key }
            let definition = MarkerCatalog.definition(for: key)
            return NoopLabMarkerState(
                key: key,
                displayName: fixedEntry?.name ?? Self.name(for: key),
                canonicalUnit: definition?.canonicalUnit ?? fixedEntry?.unit ?? readings.last?.unit ?? "",
                decimals: definition?.decimals ?? fixedEntry?.decimals ?? 2,
                history: readings
            )
        }
        unavailable = false
        hasLoaded = true
    }

    static func canonicalKey(_ key: String) -> String {
        guard key.hasPrefix("custom_") else { return key }
        let bare = String(key.dropFirst("custom_".count))
        return MarkerCatalog.definition(for: bare) != nil ? bare : key
    }

    static let customNamesKey = "labs.customMarkerNames"

    static func rememberName(_ name: String, for key: String) {
        guard key.hasPrefix("custom_") else { return }
        var names = UserDefaults.standard.dictionary(forKey: customNamesKey) as? [String: String] ?? [:]
        names[key] = name
        UserDefaults.standard.set(names, forKey: customNamesKey)
    }

    static func name(for key: String) -> String {
        if let definition = MarkerCatalog.definition(for: key) { return definition.displayName }
        if let saved = (UserDefaults.standard.dictionary(forKey: customNamesKey) as? [String: String])?[key] {
            return saved
        }
        let words = key.replacingOccurrences(of: "custom_", with: "").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    private static func emptyStates() -> [NoopLabMarkerState] {
        markerKeys.map {
            NoopLabMarkerState(
                key: $0.key,
                displayName: $0.name,
                canonicalUnit: MarkerCatalog.definition(for: $0.key)?.canonicalUnit ?? $0.unit,
                decimals: MarkerCatalog.definition(for: $0.key)?.decimals ?? $0.decimals,
                history: []
            )
        }
    }

    private static func purgeLegacyDisplayMirror() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "noop.html.last-lab-draw") != nil { defaults.removeObject(forKey: "noop.html.last-lab-draw") }
        for marker in markerKeys {
            if defaults.object(forKey: "noop.html.marker.\(marker.name).value") != nil { defaults.removeObject(forKey: "noop.html.marker.\(marker.name).value") }
            if defaults.object(forKey: "noop.html.marker.\(marker.name).date") != nil { defaults.removeObject(forKey: "noop.html.marker.\(marker.name).date") }
        }
    }
}
