import Foundation
import os

enum JournalCatalogBackupKeys {
    static let items = "journal.catalog.v2"
    static let legacyCustom = "journal.customQuestions"
    static let legacyHidden = "journal.hiddenQuestions"
}

@MainActor
final class JournalCatalogStore: ObservableObject {

    nonisolated static let starterQuestions: [String] = [
        "Did you drink any alcohol?",
        "Did you have caffeine late in the day?",
        "Did you view a screen in bed?",
        "Did you eat close to bedtime?",
        "Did you feel stressed?",
        "Did you use a sauna?",
        "Did you share your bed?",
        "Did you feel sick or ill?",
        "Did you take magnesium?",
        "Did you read before bed?",
    ]

    nonisolated static let starterGroups: [String: JournalGroup] = [
        "Did you drink any alcohol?": .nutrition,
        "Did you have caffeine late in the day?": .nutrition,
        "Did you eat close to bedtime?": .nutrition,
        "Did you take magnesium?": .supplements,
        "Did you view a screen in bed?": .lifestyle,
        "Did you use a sauna?": .lifestyle,
        "Did you share your bed?": .lifestyle,
        "Did you read before bed?": .lifestyle,
        "Did you feel sick or ill?": .health,
        "Did you feel stressed?": .behaviour,
    ]

    @Published var items: [JournalCatalogItem] { didSet { persistItems() } }

    private let d = UserDefaults.standard
    private enum K {
        static let items = JournalCatalogBackupKeys.items

        static let custom = JournalCatalogBackupKeys.legacyCustom
        static let hidden = JournalCatalogBackupKeys.legacyHidden
    }

    init() {
        if let blob = d.data(forKey: K.items),
           let decoded = try? JSONDecoder().decode([JournalCatalogItem].self, from: blob) {
            items = decoded
        } else {

            items = Self.migrateLegacy(
                custom: d.stringArray(forKey: K.custom) ?? [],
                hidden: d.stringArray(forKey: K.hidden) ?? [])
            persistItems()
        }
    }

    private func persistItems() {
        if let blob = try? JSONEncoder().encode(items) { d.set(blob, forKey: K.items) }
        Self.symbolCache.withLock { $0 = nil }
    }

    struct Pick: Sendable { let symbol: String?; let color: String? }

    nonisolated static func picked(for question: String) -> Pick? {
        symbolCache.withLock { cache in
            if cache == nil {
                let blob = UserDefaults.standard.data(forKey: JournalCatalogBackupKeys.items)
                let items = blob.flatMap { try? JSONDecoder().decode([JournalCatalogItem].self, from: $0) } ?? []
                cache = Dictionary(items.compactMap { i in
                    i.symbol == nil && i.color == nil ? nil : (i.canonical, Pick(symbol: i.symbol, color: i.color))
                }, uniquingKeysWith: { a, _ in a })
            }
            return cache?[question]
        }
    }
    private nonisolated static let symbolCache = OSAllocatedUnfairLock<[String: Pick]?>(initialState: nil)

    func setLook(symbol: String?, color: String?, for q: String) {
        let key = Self.norm(q)
        guard let i = items.firstIndex(where: { Self.norm($0.canonical) == key }) else { return }
        items[i].symbol = symbol
        items[i].color = color
    }

    nonisolated static func migrateLegacy(custom: [String], hidden: [String]) -> [JournalCatalogItem] {
        var out: [JournalCatalogItem] = []
        var seen = Set<String>()
        var i = 0
        for q in custom {
            let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = norm(q)
            guard !t.isEmpty, seen.insert(key).inserted else { continue }
            out.append(JournalCatalogItem(canonical: t, displayName: nil, kind: .bool,
                                          group: .other, sortIndex: i, hidden: false, custom: true))
            i += 1
        }
        for q in hidden {
            let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = norm(q)
            guard !t.isEmpty else { continue }
            if let idx = out.firstIndex(where: { norm($0.canonical) == key }) {
                out[idx].hidden = true
            } else if seen.insert(key).inserted {
                out.append(JournalCatalogItem(canonical: t, displayName: nil, kind: .bool,
                                              group: Self.starterGroups[t] ?? .other,
                                              sortIndex: i, hidden: true, custom: false))
                i += 1
            }
        }
        return out
    }

    var customQuestions: [String] {
        get { items.filter { $0.custom }.sorted { $0.sortIndex < $1.sortIndex }.map(\.canonical) }
        set {

            let keys = Set(newValue.map { Self.norm($0) })
            items.removeAll { $0.custom && !keys.contains(Self.norm($0.canonical)) }
            let existing = Set(items.map { Self.norm($0.canonical) })
            var next = nextSortIndex()
            for q in newValue {
                let key = Self.norm(q)
                let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty, !existing.contains(key) else { continue }
                items.append(JournalCatalogItem(canonical: t, displayName: nil, kind: .bool,
                                                group: .other, sortIndex: next,
                                                hidden: false, custom: true))
                next += 1
            }
        }
    }

    var hiddenQuestions: [String] {
        items.filter { $0.hidden }.map(\.canonical)
    }

    private func nextSortIndex() -> Int { (items.map(\.sortIndex).max() ?? -1) + 1 }

    nonisolated static func norm(_ s: String) -> String {
        s.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }

    nonisolated static func mergeCatalog(imported: [String], custom: [String],
                                         hidden: [String] = []) -> [String] {
        let hiddenSet = Set(hidden.map(norm))
        var seen = Set<String>()
        var out: [String] = []
        for q in imported + starterQuestions + custom {

            let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = norm(q)
            if !t.isEmpty, !hiddenSet.contains(key), seen.insert(key).inserted { out.append(t) }
        }
        return out
    }

    func resolvedItems(imported: [String], includeHidden: Bool = false) -> [JournalCatalogItem] {
        var byKey: [String: JournalCatalogItem] = [:]
        for it in items { byKey[Self.norm(it.canonical)] = it }

        let aliased = Set(aliasMap().keys)

        var out: [JournalCatalogItem] = []
        var seen = Set<String>()
        var fallbackIndex = (items.map(\.sortIndex).max() ?? -1) + 1
        for q in imported + Self.starterQuestions {
            let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = Self.norm(q)
            guard !t.isEmpty, !aliased.contains(key), seen.insert(key).inserted else { continue }
            if let saved = byKey[key] {
                out.append(saved)
            } else {
                out.append(JournalCatalogItem(canonical: t, displayName: nil, kind: .bool,
                                              group: Self.starterGroups[t] ?? .other,
                                              sortIndex: fallbackIndex, hidden: false, custom: false))
                fallbackIndex += 1
            }
        }

        for it in items where it.custom && !seen.contains(Self.norm(it.canonical))
            && !aliased.contains(Self.norm(it.canonical)) {
            seen.insert(Self.norm(it.canonical))
            out.append(it)
        }
        if !includeHidden { out.removeAll { $0.hidden } }
        return out
    }

    func aliasMap() -> [String: String] {
        Self.aliasMap(items)
    }

    nonisolated static func aliasMap(_ items: [JournalCatalogItem]) -> [String: String] {
        var out: [String: String] = [:]
        for item in items {
            for alias in item.aliases {
                let key = norm(alias)
                guard !key.isEmpty, key != norm(item.canonical) else { continue }
                out[key] = item.canonical
            }
        }
        return out
    }

    nonisolated static func aliasOrder(_ items: [JournalCatalogItem]) -> [String: Int] {
        var out: [String: Int] = [:]
        for item in items {
            for (index, alias) in item.aliases.enumerated() {
                out[norm(alias)] = index
            }
        }
        return out
    }

    nonisolated static func persistedItems(_ defaults: UserDefaults = .standard) -> [JournalCatalogItem] {
        guard let blob = defaults.data(forKey: K.items),
              let decoded = try? JSONDecoder().decode([JournalCatalogItem].self, from: blob) else { return [] }
        return decoded
    }

    func merge(_ source: String, into target: String) {
        let sourceKey = Self.norm(source)
        let targetKey = Self.norm(target)
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, sourceKey != targetKey else { return }

        var carried: [String] = []
        if let idx = items.firstIndex(where: { Self.norm($0.canonical) == sourceKey }) {
            carried = items[idx].aliases
            items[idx].aliases = []
        }

        edit(target) { item in
            for candidate in [trimmed] + carried {
                let key = Self.norm(candidate)
                guard key != Self.norm(item.canonical),
                      !item.aliases.contains(where: { Self.norm($0) == key }) else { continue }
                item.aliases.append(candidate)
            }
        }
    }

    func unmerge(_ source: String) {
        let key = Self.norm(source)
        for idx in items.indices {
            items[idx].aliases.removeAll { Self.norm($0) == key }
        }
    }

    func aliases(of canonical: String) -> [String] {
        item(for: canonical)?.aliases ?? []
    }

    func item(for canonical: String) -> JournalCatalogItem? {
        let key = Self.norm(canonical)
        return items.first { Self.norm($0.canonical) == key }
    }

    private func edit(_ canonical: String, mutate: (inout JournalCatalogItem) -> Void) {
        let key = Self.norm(canonical)
        if let idx = items.firstIndex(where: { Self.norm($0.canonical) == key }) {
            mutate(&items[idx])
        } else {
            let t = canonical.trimmingCharacters(in: .whitespacesAndNewlines)
            var fresh = JournalCatalogItem(canonical: t, displayName: nil, kind: .bool,
                                           group: Self.starterGroups[t] ?? .other,
                                           sortIndex: nextSortIndex(), hidden: false, custom: false)
            mutate(&fresh)
            items.append(fresh)
        }
    }

    func rename(_ canonical: String, to displayName: String) {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        edit(canonical) { $0.displayName = trimmed.isEmpty ? nil : trimmed }
    }

    func setGroup(_ canonical: String, to group: JournalGroup) {
        edit(canonical) { $0.group = group }
    }

    func setKind(_ canonical: String, to kind: JournalKind) {
        edit(canonical) { $0.kind = kind }
    }

    func displayName(for canonical: String) -> String {
        item(for: canonical)?.displayName ?? canonical.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func isCustom(_ q: String) -> Bool {
        let key = Self.norm(q)
        return items.contains { Self.norm($0.canonical) == key && $0.custom }
    }

    func addCustom(_ q: String, kind: JournalKind = .bool, group: JournalGroup = .other, symbol: String? = nil,
                   color: String? = nil) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let key = Self.norm(t)
        guard !items.contains(where: { Self.norm($0.canonical) == key }) else { return }
        items.append(JournalCatalogItem(canonical: t, displayName: nil, kind: kind,
                                        group: group, sortIndex: nextSortIndex(),
                                        hidden: false, custom: true, symbol: symbol, color: color))
    }

    func remove(_ q: String) {
        let key = Self.norm(q)
        if isCustom(q) {
            items.removeAll { Self.norm($0.canonical) == key }
        } else {
            edit(q) { $0.hidden = true }
        }
    }

    func restore(_ q: String) {
        let key = Self.norm(q)
        if let idx = items.firstIndex(where: { Self.norm($0.canonical) == key }) {
            items[idx].hidden = false
        }
    }
}

enum JournalKind: Equatable, Codable {
    case bool
    case numeric(unitLabel: String?)

    var isNumeric: Bool { if case .numeric = self { return true } else { return false } }
    var unitLabel: String? { if case let .numeric(u) = self { return u } else { return nil } }
}

enum JournalGroup: String, CaseIterable, Codable {
    case supplements
    case nutrition
    case lifestyle
    case health
    case behaviour
    case other

    static let displayOrder: [JournalGroup] = [.nutrition, .supplements, .lifestyle, .health, .behaviour, .other]

    var title: String {
        switch self {
        case .supplements: return String(localized: "Supplements")
        case .nutrition:   return String(localized: "Nutrition")
        case .lifestyle:   return String(localized: "Lifestyle")
        case .health:      return String(localized: "Health")
        case .behaviour:   return String(localized: "Behaviour")
        case .other:       return String(localized: "Other")
        }
    }
}

struct JournalCatalogItem: Equatable, Codable, Identifiable {

    var canonical: String

    var displayName: String?
    var kind: JournalKind
    var group: JournalGroup
    var sortIndex: Int
    var hidden: Bool

    var custom: Bool

    var aliases: [String]

    var symbol: String?

    var color: String?

    var id: String { canonical }

    var display: String {
        displayName ?? canonical
    }

    init(canonical: String, displayName: String?, kind: JournalKind, group: JournalGroup,
         sortIndex: Int, hidden: Bool, custom: Bool, aliases: [String] = [], symbol: String? = nil,
         color: String? = nil) {
        self.symbol = symbol
        self.color = color
        self.canonical = canonical
        self.displayName = displayName
        self.kind = kind
        self.group = group
        self.sortIndex = sortIndex
        self.hidden = hidden
        self.custom = custom
        self.aliases = aliases
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        canonical = try c.decode(String.self, forKey: .canonical)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        kind = try c.decode(JournalKind.self, forKey: .kind)
        group = try c.decode(JournalGroup.self, forKey: .group)
        sortIndex = try c.decode(Int.self, forKey: .sortIndex)
        hidden = try c.decode(Bool.self, forKey: .hidden)
        custom = try c.decode(Bool.self, forKey: .custom)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        color = try c.decodeIfPresent(String.self, forKey: .color)
    }
}
