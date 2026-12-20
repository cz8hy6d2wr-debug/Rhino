import Foundation

struct CoachConversation: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    let createdAt: Date
    var updatedAt: Date
    var messages: [ChatMessage]

    var earlierMessages: [ChatMessage] = []

    var titleByUser = false

    var origin: String?

    var followUps: [String] = []

    var charts: [String: CoachChartSnapshot]

    var summary: String?

    var isUnsaved: Bool? = nil

    var vanishesAt: Date? = nil

    var summarizedCount: Int?

    var archived: Bool

    var pinned: Bool

    var isAutoOnly: Bool {
        !messages.isEmpty && !messages.contains { $0.role == .user }
    }

    init(id: UUID = UUID(),
         title: String = "",
         createdAt: Date = Date(),
         updatedAt: Date = Date(),
         messages: [ChatMessage] = [],
         charts: [String: CoachChartSnapshot] = [:],
         summary: String? = nil,
         summarizedCount: Int? = nil,
         archived: Bool = false,
         pinned: Bool = false) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
        self.charts = charts
        self.summary = summary
        self.summarizedCount = summarizedCount
        self.archived = archived
        self.pinned = pinned
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, messages, charts, summary, summarizedCount, archived
        case pinned, earlierMessages, titleByUser, origin, followUps, isUnsaved, vanishesAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        messages = try c.decode([ChatMessage].self, forKey: .messages)
        charts = try c.decodeIfPresent([String: CoachChartSnapshot].self, forKey: .charts) ?? [:]
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        summarizedCount = try c.decodeIfPresent(Int.self, forKey: .summarizedCount)
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        earlierMessages = try c.decodeIfPresent([ChatMessage].self, forKey: .earlierMessages) ?? []
        titleByUser = try c.decodeIfPresent(Bool.self, forKey: .titleByUser) ?? false
        origin = try c.decodeIfPresent(String.self, forKey: .origin)
        followUps = try c.decodeIfPresent([String].self, forKey: .followUps) ?? []
        isUnsaved = try c.decodeIfPresent(Bool.self, forKey: .isUnsaved)
        vanishesAt = try c.decodeIfPresent(Date.self, forKey: .vanishesAt)
    }

    func hasVanished(at now: Date = Date()) -> Bool { vanishesAt.map { $0 <= now } ?? false }

    func matches(search query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let haystack = ([title, summary ?? ""] + (earlierMessages + messages).map(\.text)).joined(separator: "\n")
        return haystack.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    func markdownExport(coachName: String) -> String {
        let stamp = updatedAt.formatted(date: .abbreviated, time: .shortened)
        var out = ["# \(title.isEmpty ? "Coach conversation" : title)", "*\(stamp)*", ""]
        for message in earlierMessages + messages {
            let who = message.role == .user ? "**You**" : "**\(coachName)**"
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {

                if charts[message.id.uuidString] != nil { out.append("\(who): *[chart]*") }
                continue
            }
            out.append("\(who): \(text)")
            out.append("")
        }
        return out.joined(separator: "\n")
    }

    static func autoTitle(from messages: [ChatMessage]) -> String {
        guard let first = messages.first(where: { $0.role == .user })?.text
            .trimmingCharacters(in: .whitespacesAndNewlines), !first.isEmpty else { return "New chat" }
        let oneLine = first.replacingOccurrences(of: "\n", with: " ")
        return oneLine.count > 48 ? String(oneLine.prefix(48)) + "…" : oneLine
    }
}

enum CoachConversationStore {

    static let maxConversations = 50

    static let maxMessagesPerConversation = 200

    private static var fileURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("com.noopapp.noop", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("coach-conversations.json")
    }

    static let olderFileName = "coach-conversations-older.json"

    private static var olderFileURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent(olderFileName)
    }

    static func load() -> [CoachConversation] {
        if let data = try? Data(contentsOf: fileURL),
           let convos = try? JSONDecoder().decode([CoachConversation].self, from: data) {
            return convos.filter { !$0.hasVanished() }
        }
        let legacy = CoachTranscriptStore.load()
        guard !legacy.isEmpty else { return [] }
        let migrated = CoachConversation(title: CoachConversation.autoTitle(from: legacy),
                                         messages: legacy)
        save([migrated])
        return [migrated]
    }

    static func save(_ conversations: [CoachConversation]) {

        guard !DataBackup.restoredThisRun else { return }
        let files = files(for: conversations)
        if !files.older.isEmpty { upsertOlder(files.older.map(trimmed)) }
        write(files.main.map(trimmed), to: fileURL)
    }

    static func files(for conversations: [CoachConversation], now: Date = Date()) -> (main: [CoachConversation], older: [CoachConversation]) {
        let split = applyCap(conversations.filter { $0.isUnsaved != true || ($0.vanishesAt != nil && !$0.hasVanished(at: now)) })
        return (split.kept, split.overflow.filter { $0.isUnsaved != true })
    }

    private static func write(_ conversations: [CoachConversation], to url: URL) {
        guard let data = try? JSONEncoder().encode(conversations) else { return }
        try? data.write(to: url, options: .atomic)
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    static var hasOlder: Bool { FileManager.default.fileExists(atPath: olderFileURL.path) }

    static func loadOlder() -> [CoachConversation] {
        guard let data = try? Data(contentsOf: olderFileURL),
              let older = try? JSONDecoder().decode([CoachConversation].self, from: data) else { return [] }
        return older.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func upsertOlder(_ conversations: [CoachConversation]) {
        guard !conversations.isEmpty, !DataBackup.restoredThisRun else { return }
        let ids = Set(conversations.map(\.id))
        write(conversations + loadOlder().filter { !ids.contains($0.id) }, to: olderFileURL)
    }

    @discardableResult
    static func removeOlder(_ id: UUID) -> CoachConversation? {
        guard hasOlder else { return nil }
        var older = loadOlder()
        guard let index = older.firstIndex(where: { $0.id == id }) else { return nil }
        let chat = older.remove(at: index)
        write(older, to: olderFileURL)
        return chat
    }

    static func trimmed(_ convo: CoachConversation) -> CoachConversation {
        var c = convo
        guard c.messages.count > maxMessagesPerConversation || !c.charts.isEmpty else { return c }
        let overflow = max(0, c.messages.count - maxMessagesPerConversation)
        c.earlierMessages += c.messages.prefix(overflow)
        c.messages = Array(c.messages.suffix(maxMessagesPerConversation))
        let live = Set(c.messages.map { $0.id.uuidString })
        c.charts = c.charts.filter { live.contains($0.key) }
        return c
    }

    static func applyCap(_ conversations: [CoachConversation]) -> (kept: [CoachConversation], overflow: [CoachConversation]) {
        guard conversations.count > maxConversations else { return (conversations, []) }
        var unpinnedBudget = max(0, maxConversations - conversations.filter(\.pinned).count)
        var kept: [CoachConversation] = []
        var overflow: [CoachConversation] = []
        for convo in conversations {
            if convo.pinned || unpinnedBudget > 0 {
                if !convo.pinned { unpinnedBudget -= 1 }
                kept.append(convo)
            } else {
                overflow.append(convo)
            }
        }
        return (kept, overflow)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.removeItem(at: olderFileURL)
    }
}

enum CoachTranscriptStore {

    private static var fileURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("com.noopapp.noop", isDirectory: true)
        return dir.appendingPathComponent("coach-transcript.json")
    }

    static func load() -> [ChatMessage] {
        guard let data = try? Data(contentsOf: fileURL),
              let msgs = try? JSONDecoder().decode([ChatMessage].self, from: data) else { return [] }
        return msgs.filter { !($0.role == .assistant && $0.text.isEmpty) }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

enum CoachGhostLifetime: String, CaseIterable {
    case untilClose, hour, sixHours, day

    static let storageKey = "noop.svea.ghostLifetime"
    static var current: CoachGhostLifetime {
        UserDefaults.standard.string(forKey: storageKey).flatMap(CoachGhostLifetime.init(rawValue:)) ?? .untilClose
    }

    var seconds: TimeInterval? {
        switch self {
        case .untilClose: nil
        case .hour: 3_600
        case .sixHours: 6 * 3_600
        case .day: 24 * 3_600
        }
    }

    var title: String {
        switch self {
        case .untilClose: String(localized: "When I close Aura")
        case .hour: String(localized: "After 1 hour")
        case .sixHours: String(localized: "After 6 hours")
        case .day: String(localized: "After 24 hours")
        }
    }
}
