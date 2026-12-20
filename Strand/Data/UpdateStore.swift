import Foundation
import Combine

struct UpdateItem: Identifiable, Codable, Equatable {

    enum Kind: String, Codable {
        case dismissedCard
        case whatsNew
        case reading
        case strapAlert

        case newVersion

        var defaultCategory: Category {
            switch self {
            case .dismissedCard, .strapAlert: return .statusReminder
            case .whatsNew, .reading, .newVersion: return .informative
            }
        }
    }

    enum Category: String, Codable {
        case actionable
        case informative
        case statusReminder
    }

    enum Priority: String, Codable {
        case low, normal, high
    }

    let id: UUID
    var kind: Kind
    var title: String
    var message: String
    var date: Date
    var read: Bool

    var deepLink: String?

    var restorePayload: String?
    var category: Category
    var priority: Priority
    var expiresAt: Date?

    var keptUntil: Date?
    var alertKey: String?
    var actionRequired: Bool
    var planProposalId: UUID?
    var showOnToday: Bool

    init(id: UUID = UUID(), kind: Kind, title: String, message: String,
         date: Date = Date(), read: Bool = false,
         deepLink: String? = nil, restorePayload: String? = nil,
         category: Category? = nil, priority: Priority = .normal,
         expiresAt: Date? = nil, keptUntil: Date? = nil, alertKey: String? = nil, actionRequired: Bool = false,
         planProposalId: UUID? = nil, showOnToday: Bool = false) {
        self.id = id
        self.kind = kind
        self.title = title
        self.message = message
        self.date = date
        self.read = read
        self.deepLink = deepLink
        self.restorePayload = restorePayload
        self.category = category ?? kind.defaultCategory
        self.priority = priority
        self.expiresAt = expiresAt
        self.keptUntil = keptUntil
        self.alertKey = alertKey
        self.actionRequired = actionRequired
        self.planProposalId = planProposalId
        self.showOnToday = showOnToday
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        message = try c.decode(String.self, forKey: .message)
        date = try c.decode(Date.self, forKey: .date)
        read = try c.decode(Bool.self, forKey: .read)
        deepLink = try c.decodeIfPresent(String.self, forKey: .deepLink)
        restorePayload = try c.decodeIfPresent(String.self, forKey: .restorePayload)
        category = try c.decodeIfPresent(Category.self, forKey: .category) ?? kind.defaultCategory
        priority = try c.decodeIfPresent(Priority.self, forKey: .priority) ?? .normal
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        keptUntil = try c.decodeIfPresent(Date.self, forKey: .keptUntil)
        alertKey = try c.decodeIfPresent(String.self, forKey: .alertKey)
        actionRequired = try c.decodeIfPresent(Bool.self, forKey: .actionRequired) ?? false
        planProposalId = try c.decodeIfPresent(UUID.self, forKey: .planProposalId)
        showOnToday = try c.decodeIfPresent(Bool.self, forKey: .showOnToday) ?? false
    }
}

@MainActor
final class UpdateStore: ObservableObject {

    static let shared = UpdateStore()

    @Published private(set) var items: [UpdateItem] {
        didSet { persist() }
    }

    @Published var restoreRequest: String?

    private let d = UserDefaults.standard
    private enum K {
        static let items = "updates.items"
        static let lastSeededVersion = "updates.lastSeededWhatsNewVersion"
    }

    private static let maxItems = 50

    nonisolated static let findingKeep: TimeInterval = 90 * 24 * 60 * 60
    private static let dedupWindow: TimeInterval = 30 * 60

    private init() {
        if let data = d.data(forKey: K.items),
           let decoded = try? JSONDecoder().decode([UpdateItem].self, from: data) {
            items = decoded
        } else {
            items = []
        }
        pruneExpired()
    }

    var sortedItems: [UpdateItem] { items.sorted { $0.date > $1.date } }

    var unreadCount: Int { items.lazy.filter { !$0.read }.count }

    func post(_ item: UpdateItem) {
        if Self.isEvictable(item),
           let i = items.firstIndex(where: {
               $0.kind == item.kind && $0.deepLink == item.deepLink
                   && item.date.timeIntervalSince($0.date) < Self.dedupWindow
                   && item.date.timeIntervalSince($0.date) >= 0
           }) {

            items[i].date = item.date
            items[i].title = item.title
            items[i].message = item.message
            items[i].read = false
        } else {
            items.append(item)
        }
        evictOverflow()
        pruneExpired()
    }

    func postOrRefreshAlert(key: String, title: String, message: String,
                            deepLink: String? = nil, expiresAt: Date, keptUntil: Date? = nil,
                            read: Bool = false, now: Date = Date()) {
        pruneExpired(now: now)
        if let i = items.firstIndex(where: { $0.alertKey == key }) {
            items[i].title = title
            items[i].message = message
            items[i].date = now
            items[i].read = read
            items[i].deepLink = deepLink
            items[i].expiresAt = expiresAt
            items[i].keptUntil = keptUntil
        } else {
            items.append(UpdateItem(
                kind: .strapAlert,
                title: title,
                message: message,
                date: now,
                read: read,
                deepLink: deepLink,
                category: .statusReminder,
                expiresAt: expiresAt,
                keptUntil: keptUntil,
                alertKey: key
            ))
        }
        pruneExpired(now: now)
    }

    private static func isEvictable(_ item: UpdateItem) -> Bool {
        item.category == .informative
    }

    private func evictOverflow() {
        let informationalCount = items.lazy.filter { Self.isEvictable($0) }.count
        guard informationalCount > Self.maxItems else { return }
        var toRemove = informationalCount - Self.maxItems

        let orderedOldest = items.enumerated().sorted { $0.element.date < $1.element.date }
        var removeIDs = Set<UUID>()
        for (_, item) in orderedOldest where toRemove > 0 {
            if Self.isEvictable(item) {
                removeIDs.insert(item.id)
                toRemove -= 1
            }
        }
        if !removeIDs.isEmpty { items.removeAll { removeIDs.contains($0.id) } }
    }

    func pruneExpired(now: Date = Date()) {
        for i in items.indices where !items[i].read {
            if let expiresAt = items[i].expiresAt, expiresAt <= now,
               let keptUntil = items[i].keptUntil, keptUntil > now { items[i].read = true }
        }
        let expiredIDs = Set(items.compactMap { item -> UUID? in
            guard item.category != .actionable,
                  let expiresAt = item.expiresAt,
                  expiresAt <= now,
                  (item.keptUntil ?? .distantPast) <= now else { return nil }
            return item.id
        })
        guard !expiredIDs.isEmpty else { return }
        items.removeAll { expiredIDs.contains($0.id) }
    }

    func refresh(_ id: UUID, message: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].message = message
        items[i].date = Date()
        items[i].read = false
    }

    func markRead(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), !items[i].read else { return }
        items[i].read = true
    }

    func markAllRead() {
        guard items.contains(where: { !$0.read }) else { return }
        for i in items.indices { items[i].read = true }
    }

    func settle(read: Set<UUID>, remove: Set<UUID>) {
        guard !read.isEmpty || !remove.isEmpty else { return }
        var next = items
        next.removeAll { remove.contains($0.id) }
        for i in next.indices where read.contains(next[i].id) { next[i].read = true }
        guard next != items else { return }
        items = next
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    func clearAll() {
        guard !items.isEmpty else { return }
        items.removeAll()
    }

    func requestRestore(_ item: UpdateItem) {
        if let payload = item.restorePayload {
            restoreRequest = payload
        }
        remove(item.id)
    }

    static let bugReportLink = "aura://report-bug"
    private static let bugReportNoteKey = "noop.inbox.bugReportNote.posted"

    func seedBugReportNoteIfNeeded(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Self.bugReportNoteKey) else { return }
        defaults.set(true, forKey: Self.bugReportNoteKey)
        post(UpdateItem(kind: .reading,
                        title: String(localized: "Found a bug? Shake your phone"),
                        message: String(localized: "Thanks for testing Aura. A shake opens a report with what's needed to fix it. Nothing leaves your phone unless you send it."),
                        deepLink: Self.bugReportLink, category: .informative))
    }

    func seedWhatsNewIfNeeded(version: String = AppChangelog.currentVersion,
                              title: String = AppChangelog.releases.first?.title ?? "",
                              summary: String? = nil) {
        guard !version.isEmpty else { return }

        for i in items.indices where items[i].kind == .whatsNew {
            if items[i].message.hasPrefix("Noop ") { items[i].message = "Aura " + items[i].message.dropFirst(5) }
            if items[i].title.hasPrefix("Noop Aura ") { items[i].title = "Aura " + items[i].title.dropFirst(10) }
            if items[i].title.hasPrefix("What's new in Noop ") { items[i].title = "What's new in Aura " + items[i].title.dropFirst(19) }
        }

        if !title.isEmpty, let index = items.firstIndex(where: {
            $0.kind == .whatsNew && $0.message.contains(" \(version) is here") && $0.title != title
        }) {
            items[index].title = title
        }

        let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
        let seededKey = build.isEmpty ? version : "\(version) (\(build))"
        guard d.string(forKey: K.lastSeededVersion) != seededKey else { return }

        d.set(seededKey, forKey: K.lastSeededVersion)

        if !build.isEmpty, items.contains(where: { $0.kind == .whatsNew && $0.message.contains(" \(version) is here") }) {
            items.removeAll { $0.kind == .whatsNew && $0.message.hasPrefix("Build ") }
            post(UpdateItem(kind: .whatsNew,
                            title: "Aura \(version) (\(build)) installed",
                            message: "Build \(build) is on this phone. Tap to read what's new."))
            return
        }
        let message = summary ?? "Aura \(version) is here. Tap to read what's new."
        let fallbackTitle = "What's new in Aura \(version)"
        post(UpdateItem(
            kind: .whatsNew,
            title: title.isEmpty ? fallbackTitle : title,
            message: message
        ))
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        d.set(data, forKey: K.items)
    }
}
