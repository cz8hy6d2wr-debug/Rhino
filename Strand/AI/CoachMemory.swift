import Foundation

@MainActor
final class CoachMemory: ObservableObject {

    enum Category: String, Codable, CaseIterable {
        case goal, injury, preference, physiology, schedule, other

        var label: String {
            switch self {
            case .goal:       return "Goal"
            case .injury:     return "Injury"
            case .preference: return "Preference"
            case .physiology: return "Physiology"
            case .schedule:   return "Schedule"
            case .other:      return "Other"
            }
        }

        var symbol: String {
            switch self {
            case .goal:       return "target"
            case .injury:     return "bandage"
            case .preference: return "heart"
            case .physiology: return "waveform.path.ecg"
            case .schedule:   return "calendar"
            case .other:      return "note.text"
            }
        }
    }

    enum Importance: String, Codable { case pinned, normal }

    enum Verification: String, Codable {
        case hypothesis
        case pendingConfirmation
        case confirmed

        var label: String {
            switch self {
            case .hypothesis: return "Hypothesis"
            case .pendingConfirmation: return "Needs confirmation"
            case .confirmed: return "Confirmed"
            }
        }
    }

    enum Sensitivity: String, Codable {
        case ordinary
        case health
    }

    enum Source: String, Codable {
        case user
        case coachTool
        case conversationSummary
        case legacy
    }

    struct Evidence: Codable, Equatable {
        let source: Source
        let referenceID: String?
        let recordedAt: Date
    }

    struct Revision: Codable, Equatable {
        let previousText: String
        let changedAt: Date
    }

    struct MemoryFact: Identifiable, Codable, Equatable {
        let id: UUID
        var text: String
        var category: Category
        var importance: Importance
        var createdAt: Date
        var verification: Verification
        var sensitivity: Sensitivity
        var source: Source
        var validFrom: Date
        var validUntil: Date?
        var evidenceCount: Int
        var evidence: [Evidence]
        var revisions: [Revision]

        init(id: UUID = UUID(),
             text: String,
             category: Category = .other,
             importance: Importance = .normal,
             createdAt: Date = Date(),
             verification: Verification = .confirmed,
             sensitivity: Sensitivity = .ordinary,
             source: Source = .user,
             validFrom: Date? = nil,
             validUntil: Date? = nil,
             evidenceCount: Int = 1,
             evidence: [Evidence]? = nil,
             revisions: [Revision] = []) {
            self.id = id
            self.text = text
            self.category = category
            self.importance = importance
            self.createdAt = createdAt
            self.verification = verification
            self.sensitivity = sensitivity
            self.source = source
            self.validFrom = validFrom ?? createdAt
            self.validUntil = validUntil
            self.evidenceCount = max(1, evidenceCount)
            self.evidence = evidence ?? [
                Evidence(source: source, referenceID: nil, recordedAt: createdAt)
            ]
            self.revisions = revisions
        }

        private enum CodingKeys: String, CodingKey {
            case id, text, category, importance, createdAt, verification, sensitivity
            case source, validFrom, validUntil, evidenceCount, evidence, revisions
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            text = try c.decode(String.self, forKey: .text)
            category = try c.decodeIfPresent(Category.self, forKey: .category) ?? .other
            importance = try c.decodeIfPresent(Importance.self, forKey: .importance) ?? .normal
            createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
            verification = try c.decodeIfPresent(Verification.self, forKey: .verification) ?? .confirmed
            sensitivity = try c.decodeIfPresent(Sensitivity.self, forKey: .sensitivity) ?? .ordinary
            source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .legacy
            validFrom = try c.decodeIfPresent(Date.self, forKey: .validFrom) ?? createdAt
            validUntil = try c.decodeIfPresent(Date.self, forKey: .validUntil)
            evidenceCount = max(1, try c.decodeIfPresent(Int.self, forKey: .evidenceCount) ?? 1)
            evidence = try c.decodeIfPresent([Evidence].self, forKey: .evidence)
                ?? [Evidence(source: source, referenceID: nil, recordedAt: createdAt)]
            revisions = try c.decodeIfPresent([Revision].self, forKey: .revisions) ?? []
        }
    }

    static let shared = CoachMemory()

    @Published private(set) var facts: [MemoryFact] { didSet { saveFacts() } }

    private let d: UserDefaults
    private static let factsKey = "ai.memory.facts"

    static let maxFacts = 120

    init(defaults: UserDefaults = .standard) {
        self.d = defaults
        self.facts = (try? JSONDecoder().decode([MemoryFact].self,
                                                from: defaults.data(forKey: Self.factsKey) ?? Data())) ?? []
    }

    @discardableResult
    func add(_ text: String,
             category: Category = .other,
             importance: Importance = .normal,
             source: Source = .user,
             referenceID: String? = nil,
             confirmedByUser: Bool = false,
             validUntil: Date? = nil) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        let key = Self.normalize(clean)
        if let idx = facts.firstIndex(where: {
            $0.category == category && Self.isNearDuplicate(Self.normalize($0.text), key, category: category)
        }) {

            facts[idx].text = clean
            facts[idx].evidenceCount += 1
            facts[idx].evidence.append(Evidence(source: source,
                                                referenceID: referenceID,
                                                recordedAt: Date()))
            if facts[idx].evidence.count > 20 {
                facts[idx].evidence.removeFirst(facts[idx].evidence.count - 20)
            }
            if importance == .pinned { facts[idx].importance = .pinned }
            if confirmedByUser { facts[idx].verification = .confirmed }

            if let validUntil { facts[idx].validUntil = validUntil }
            facts[idx].createdAt = Date()
            facts.sort { $0.createdAt > $1.createdAt }
            return true
        }
        let needsConfirmation = category == .injury || category == .physiology || category == .goal
        let verification: Verification
        if confirmedByUser {
            verification = .confirmed
        } else {
            verification = needsConfirmation ? .pendingConfirmation : .hypothesis
        }
        let fact = MemoryFact(
            text: clean,
            category: category,
            importance: importance,
            verification: verification,
            sensitivity: (category == .injury || category == .physiology) ? .health : .ordinary,
            source: source,
            validUntil: validUntil,
            evidence: [Evidence(source: source, referenceID: referenceID, recordedAt: Date())]
        )
        var updated = [fact] + facts
        if updated.count > Self.maxFacts {

            guard let dropIdx = Self.evictionIndex(in: updated), dropIdx != updated.startIndex else {
                return false
            }
            updated.remove(at: dropIdx)
        }
        facts = updated
        return true
    }

    static func evictionIndex(in facts: [MemoryFact], now: Date = Date()) -> Int? {
        guard !facts.isEmpty else { return nil }
        let expired = facts.indices.filter { facts[$0].validUntil.map { $0 < now } ?? false }
        if let index = expired.min(by: { lhs, rhs in
            if facts[lhs].createdAt != facts[rhs].createdAt {
                return facts[lhs].createdAt < facts[rhs].createdAt
            }
            return lhs > rhs
        }) {
            return index
        }
        let candidates = facts.indices.filter { facts[$0].importance != .pinned }
        return candidates.min { lhs, rhs in
            let a = facts[lhs]
            let b = facts[rhs]
            let aVerification = Self.evictionRank(a.verification)
            let bVerification = Self.evictionRank(b.verification)
            if aVerification != bVerification { return aVerification < bVerification }
            if a.evidenceCount != b.evidenceCount { return a.evidenceCount < b.evidenceCount }
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return lhs > rhs
        }
    }

    nonisolated private static func evictionRank(_ verification: Verification) -> Int {
        switch verification {
        case .hypothesis: return 0
        case .pendingConfirmation: return 1
        case .confirmed: return 2
        }
    }

    @discardableResult
    func update(_ id: UUID, text: String, confirmedByUser: Bool = false) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let idx = facts.firstIndex(where: { $0.id == id }) else { return false }
        if facts[idx].text != clean {
            facts[idx].revisions.append(Revision(previousText: facts[idx].text, changedAt: Date()))
            if facts[idx].revisions.count > 20 {
                facts[idx].revisions.removeFirst(facts[idx].revisions.count - 20)
            }
        }
        facts[idx].text = clean
        if confirmedByUser { facts[idx].verification = .confirmed }
        return true
    }

    func confirm(_ id: UUID) {
        guard let idx = facts.firstIndex(where: { $0.id == id }) else { return }
        facts[idx].verification = .confirmed
        facts[idx].evidenceCount += 1
    }

    func setImportance(_ id: UUID, _ importance: Importance) {
        guard let idx = facts.firstIndex(where: { $0.id == id }) else { return }
        facts[idx].importance = importance
    }

    func setValidUntil(_ id: UUID, _ date: Date?) {
        guard let idx = facts.firstIndex(where: { $0.id == id }) else { return }
        facts[idx].validUntil = date
    }

    func isActive(_ fact: MemoryFact, now: Date = Date()) -> Bool {
        fact.validFrom <= now && (fact.validUntil.map { $0 >= now } ?? true)
    }

    struct Reach: Equatable {

        var alwaysOn = 0

        var whenRelevant = 0

        var awaitingConfirmation = 0

        var expired = 0
    }

    static func reach(of facts: [MemoryFact], now: Date = Date()) -> Reach {
        var reach = Reach()
        for fact in facts {
            let active = fact.validFrom <= now && (fact.validUntil.map { $0 >= now } ?? true)
            guard active else { reach.expired += 1; continue }
            if fact.verification == .pendingConfirmation { reach.awaitingConfirmation += 1 }
            if fact.importance == .pinned && fact.verification == .confirmed {
                reach.alwaysOn += 1
            } else {
                reach.whenRelevant += 1
            }
        }
        return reach
    }

    func candidates(for query: String, limit: Int = 3) -> [MemoryFact] {
        let key = Self.normalize(query)
        guard !key.isEmpty else { return [] }
        let qTokens = Self.tokens(query)
        guard !qTokens.isEmpty else { return [] }
        return facts
            .filter { !Self.isNearDuplicate(Self.normalize($0.text), key, category: .injury) }
            .map { fact -> (MemoryFact, Double) in
                let tokens = Self.tokens(fact.text)
                let shared = Double(tokens.intersection(qTokens).count)
                let smaller = Double(min(tokens.count, qTokens.count))
                return (fact, smaller > 0 ? shared / smaller : 0)
            }
            .filter { $0.1 >= 0.5 }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    func firstMatch(_ query: String) -> MemoryFact? {
        let key = Self.normalize(query)
        guard !key.isEmpty else { return nil }
        return facts.first(where: { Self.isNearDuplicate(Self.normalize($0.text), key, category: .injury) })
    }

    func remove(_ id: UUID) {
        facts = facts.filter { $0.id != id }
    }

    func clearAll() {
        facts = []
    }

    var pinnedBlock: String {
        var lines: [String] = []
        let now = Date()
        let pinned = facts.filter {
            $0.importance == .pinned && $0.verification == .confirmed
                && $0.validFrom <= now
                && ($0.validUntil == nil || $0.validUntil! >= now)
        }
        if !pinned.isEmpty {
            lines.append("ALWAYS-RELEVANT FACTS ABOUT THE USER (rely on these every time):")
            for f in pinned { lines.append("• \(f.text)") }
        }
        return lines.joined(separator: "\n")
    }

    func relevantFacts(for query: String, limit: Int, now: Date = Date(),
                       excludingPinned: Bool = false) -> [MemoryFact] {
        let active = facts.filter {
            $0.validFrom <= now && ($0.validUntil == nil || $0.validUntil! >= now)
        }

        let pinned = excludingPinned
            ? []
            : active.filter { $0.importance == .pinned && $0.verification == .confirmed }
        let rest = excludingPinned
            ? active.filter { $0.importance != .pinned }
            : active.filter { !($0.importance == .pinned && $0.verification == .confirmed) }
        let qTokens = Self.tokens(query)
        let ranked = rest
            .map { fact -> (MemoryFact, Double) in (fact, Self.relevanceScore(fact, qTokens, now: now)) }

            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }

        let normalBudget = max(0, limit - pinned.count)
        return pinned + Array(ranked.prefix(normalBudget))
    }

    static let recencyHalfLifeDays: Double = 30

    static func relevanceScore(_ fact: MemoryFact, _ qTokens: Set<String>, now: Date) -> Double {
        let overlap = Double(Self.overlap(Self.tokens(fact.text), qTokens))
        guard overlap > 0 else { return 0 }
        let ageDays = max(0, now.timeIntervalSince(fact.createdAt) / 86_400)

        return overlap * exp(-log(2) * ageDays / recencyHalfLifeDays)
    }

    enum Shelf: CaseIterable { case rightNow, toCheck, always, other, ended }

    static func shelf(of fact: MemoryFact, now: Date = Date()) -> Shelf {
        if let end = fact.validUntil, end < now { return .ended }
        if fact.validUntil != nil { return .rightNow }
        if fact.verification != .confirmed { return .toCheck }
        if fact.importance == .pinned { return .always }
        return .other
    }

    static func isUntouchedSinceCreated(_ fact: MemoryFact) -> Bool {
        fact.evidenceCount == 1 && fact.evidence.count == 1 && fact.revisions.isEmpty
    }

    static func sourceChatID(of fact: MemoryFact) -> UUID? {
        fact.evidence.reversed().lazy.compactMap { $0.referenceID.flatMap(UUID.init(uuidString:)) }.first
    }

    func questionBlock(for query: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        let alwaysOn = { (f: MemoryFact) in f.importance == .pinned && f.verification == .confirmed }
        let rightNow = facts.filter { $0.validUntil != nil && isActive($0, now: now) && !alwaysOn($0) }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(6)
        var parts: [String] = []
        if !rightNow.isEmpty {
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US_POSIX")
            day.calendar = calendar
            day.dateFormat = "EEE d MMM"
            func told(_ date: Date) -> String {
                let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                                  to: calendar.startOfDay(for: now)).day ?? 0
                let when = gap == 0 ? "today" : gap == 1 ? "yesterday" : "\(gap) days ago"
                return "\(when) (\(day.string(from: date)))"
            }
            var lines = ["HOW THEY SAID THEY ARE (it may have changed since; connect to it and ask how it is "
                         + "going before you build on it):"]
            for f in rightNow {
                var line = "• \(f.text) — told you \(told(f.createdAt))"
                if let end = f.validUntil { line += ", until \(day.string(from: end))" }
                if f.verification == .hypothesis { line += " [your guess, not their words]" }
                lines.append(line)
            }
            parts.append(lines.joined(separator: "\n"))
        }
        let rightNowIDs = Set(rightNow.map(\.id))
        let relevant = relevantFacts(for: query, limit: 8, now: now, excludingPinned: true)
            .filter { !rightNowIDs.contains($0.id) }
        if !relevant.isEmpty {
            var lines = ["POSSIBLY-RELEVANT FACTS ABOUT THE USER (from memory):"]
            for f in relevant {
                switch f.verification {
                case .confirmed: lines.append("• \(f.text)")
                case .hypothesis: lines.append("• [hypothesis; \(f.evidenceCount) observation(s)] \(f.text)")
                case .pendingConfirmation: lines.append("• [unconfirmed — ask the user before relying on this] \(f.text)")
                }
            }
            parts.append(lines.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }

    func relevantBlock(for query: String, limit: Int, alreadyInContext: String = "") -> String {

        let ranked = relevantFacts(for: query, limit: limit, excludingPinned: true)
        let picked = Self.factsNotAlreadyInContext(ranked, context: alreadyInContext)
        guard !picked.isEmpty else { return "" }
        var lines = ["POSSIBLY-RELEVANT FACTS ABOUT THE USER (from memory):"]
        for f in picked {
            switch f.verification {
            case .confirmed:
                lines.append("• \(f.text)")
            case .hypothesis:
                lines.append("• [hypothesis; \(f.evidenceCount) observation(s)] \(f.text)")
            case .pendingConfirmation:
                lines.append("• [unconfirmed — ask the user before relying on this] \(f.text)")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func expiryDate(from raw: String?, calendar: Calendar = .current) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              raw.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        guard let day = formatter.date(from: raw) else { return nil }
        guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) else {
            return nil
        }
        return next.addingTimeInterval(-1)
    }

    static func factsNotAlreadyInContext(_ facts: [MemoryFact], context: String) -> [MemoryFact] {
        let haystack = normalize(context)
        guard !haystack.isEmpty else { return facts }
        return facts.filter { fact in
            let needle = normalize(fact.text)
            return needle.isEmpty || !haystack.contains(needle)
        }
    }

    nonisolated private static let stopwords: Set<String> = [

        "the", "and", "but", "for", "with", "not", "you", "your", "yours", "our", "its",
        "are", "was", "were", "been", "being", "does", "did", "doing", "have", "has", "had",
        "how", "what", "why", "when", "who", "which", "where", "should", "would", "could",
        "about", "this", "that", "these", "those", "there", "here", "then", "than", "some",
        "any", "all", "can", "will", "just", "from", "into", "out", "get", "got", "much",
        "very", "more", "most", "own",

        "der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "eines",
        "und", "oder", "aber", "ich", "mir", "mich", "mein", "meine", "meinem", "meinen", "meiner",
        "du", "dir", "dich", "dein", "deine", "sie", "ihr", "wir", "uns", "man", "sich",
        "ist", "sind", "war", "waren", "bin", "bist", "sein", "habe", "hast", "hat", "hatte",
        "haben", "wird", "werden", "wurde", "kann", "kannst", "soll", "sollte", "muss", "will",
        "wie", "was", "wer", "wo", "wann", "warum", "welche", "welcher", "dass", "weil", "wenn",
        "für", "fur", "mit", "von", "vom", "zum", "zur", "auf", "aus", "bei", "nach", "über",
        "uber", "unter", "vor", "durch", "gegen", "ohne", "auch", "noch", "nur", "schon", "sehr",
        "nicht", "kein", "keine", "mehr", "immer", "wieder", "heute", "etwas",

        "los", "las", "una", "unos", "unas", "del", "que", "con", "por", "para", "como",
        "más", "mas", "pero", "sus", "esta", "este", "esto", "estos", "estas", "son", "era",
        "ser", "estar", "tengo", "tiene", "hay", "muy", "todo", "toda", "cuando", "donde",
        "porque", "qué", "cuál", "cual", "mis", "tus", "nos",

        "les", "des", "une", "dans", "pour", "avec", "sur", "par", "mais", "plus", "pas",
        "que", "qui", "quoi", "est", "sont", "était", "etait", "être", "etre", "avoir", "fait",
        "mon", "mes", "ton", "tes", "son", "ses", "nos", "vos", "leur", "cette", "ces",
        "comment", "pourquoi", "quand", "très", "tres", "tout", "toute", "aussi", "encore",

        "gli", "delle", "degli", "una", "con", "per", "come", "più", "piu", "non", "che",
        "sono", "era", "essere", "avere", "mio", "mia", "miei", "suo", "sua", "nostro",
        "questo", "questa", "quello", "quella", "quando", "dove", "perché", "perche", "molto",

        "dos", "das", "uma", "uns", "umas", "com", "por", "para", "como", "mais", "mas",
        "que", "são", "sao", "era", "ter", "tem", "meu", "minha", "meus", "seu", "sua",
        "este", "esta", "isso", "quando", "onde", "porque", "muito", "todo", "também", "tambem",

        "это", "как", "что", "для", "который", "которая", "мой", "моя", "мои", "меня", "мне",
        "тебя", "они", "она", "оно", "был", "была", "были", "быть", "есть", "нет", "или",
        "если", "когда", "где", "почему", "очень", "уже", "ещё", "еще", "так", "все", "всё",

        "jest", "być", "byc", "był", "byl", "była", "byla", "było", "bylo", "były", "byly",
        "będzie", "bedzie", "jestem", "jesteś", "jestes", "mam", "masz", "mają", "maja",
        "może", "moze", "można", "mozna", "musi", "trzeba", "powinien", "powinna",
        "nie", "tak", "czy", "jak", "ale", "lub", "albo", "oraz", "czyli", "więc", "wiec",
        "dla", "bez", "przez", "przy", "pod", "nad", "między", "miedzy",
        "mój", "moj", "moja", "moje", "moim", "moich", "mnie",
        "twój", "twoj", "twoja", "twoje", "ciebie", "nasz", "nasze", "wasz", "wasze",
        "ona", "ono", "oni", "ich", "jego", "jej", "się", "sie",
        "ten", "tego", "tym", "temu", "tej", "tych", "tam", "tutaj", "teraz",
        "który", "ktory", "która", "ktora", "które", "ktore", "którego", "ktorego",
        "aby", "żeby", "zeby", "jeśli", "jesli", "jeżeli", "jezeli", "gdy", "kiedy", "gdzie",
        "dlaczego", "dlatego", "ponieważ", "poniewaz",
        "bardzo", "już", "juz", "jeszcze", "tylko", "też", "tez", "także", "takze", "znowu",
        "wszystko", "wszystkie", "coś", "cos", "nic", "nikt",
    ]

    nonisolated static func tokens(_ s: String) -> Set<String> {
        var result: Set<String> = []
        for part in s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            addTokens(from: part, into: &result)
        }
        return result
    }

    nonisolated private static func addTokens(from part: Substring, into result: inout Set<String>) {
        var start = part.startIndex
        while start < part.endIndex {
            let ideographic = isIdeographic(part[start])
            var end = part.index(after: start)
            while end < part.endIndex, isIdeographic(part[end]) == ideographic {
                end = part.index(after: end)
            }
            let run = part[start..<end]
            if ideographic {
                addBigrams(of: run, into: &result)
            } else if run.count >= 3, !stopwords.contains(String(run)) {
                result.insert(String(run))
            }
            start = end
        }
    }

    nonisolated private static func addBigrams(of run: Substring, into result: inout Set<String>) {
        guard run.count > 1 else {
            result.insert(String(run))
            return
        }
        var index = run.startIndex
        while true {
            let next = run.index(after: index)
            guard next < run.endIndex else { return }
            result.insert(String(run[index...next]))
            index = next
        }
    }

    nonisolated private static func isIdeographic(_ character: Character) -> Bool {
        guard let value = character.unicodeScalars.first?.value else { return false }
        switch value {
        case 0x3040...0x30FF,
             0x3400...0x4DBF,
             0x4E00...0x9FFF,
             0xF900...0xFAFF,
             0x20000...0x2EBEF,
             0x2F800...0x2FA1F:
            return true
        default:
            return false
        }
    }

    private static func overlap(_ a: Set<String>, _ b: Set<String>) -> Int { a.intersection(b).count }

    static func normalize(_ s: String) -> String {
        let lowered = s.lowercased()
        let kept = lowered.map { ($0.isLetter || $0.isNumber || $0 == " ") ? $0 : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    static func inferredCategory(for text: String) -> Category {
        let normalized = normalize(text)
        let injuryTerms = [
            "injury", "injured", "pain", "ache", "sore", "diagnosed", "surgery",
            "verletzung", "verletzt", "schmerz", "operation", "entzündung",
            "lesión", "lesion", "dolor", "lastimad", "cirugía", "cirugia",
            "blessure", "blessé", "blesse", "douleur", "chirurgie",
            "infortunio", "lesione", "dolore", "chirurgia",
            "lesão", "lesao", "dores", "machucad",
            "травма", "болит", "операц",
            "受伤", "疼痛", "损伤", "手術", "手术",
        ]
        if injuryTerms.contains(where: normalized.contains) { return .injury }
        let physiologyTerms = [
            "allergy", "condition", "medication", "blood test", "lab result",
            "allergie", "erkrankung", "medikament", "blutwert", "laborwert",
            "alergia", "medicación", "medicacion", "análisis de sangre", "analisis de sangre",
            "médicament", "medicament", "analyse de sang", "maladie",
            "allergia", "farmaco", "esame del sangue", "malattia",
            "medicamento", "exame de sangue", "doença", "doenca",
            "аллерг", "лекарств", "анализ крови", "заболевание",
            "过敏", "药物", "藥物", "血液检查", "血液檢查",
        ]
        if physiologyTerms.contains(where: normalized.contains) { return .physiology }
        let goalTerms = [
            "goal", "target", "aims to", "training for", "ziel", "möchte erreichen",
            "trainiert für",
            "objetivo", "entrenando para",
            "objectif", "s entraîne pour", "s entraine pour",
            "obiettivo", "si allena per",
            "treinando para",
            "цель", "готовится к",
            "目标", "目標", "备战", "備戰",
        ]
        if goalTerms.contains(where: normalized.contains) { return .goal }
        let scheduleTerms = [
            "schedule", "weekday", "weekend", "morning", "evening",
            "zeitplan", "wochentag", "wochenende", "morgens", "abends",
            "horario", "entre semana", "fin de semana", "mañana", "manana", "tarde", "noche",
            "emploi du temps", "semaine", "week end", "matin", "soir",
            "orario", "settimana", "fine settimana", "mattina", "di sera",
            "horário", "fim de semana", "manhã", "manha", "noite",
            "расписан", "будни", "выходн", "утром", "вечером",
            "日程", "工作日", "周末", "週末", "早上", "晚上",
        ]
        if scheduleTerms.contains(where: normalized.contains) { return .schedule }
        return .preference
    }

    static let duplicateTokenOverlap: Double = 0.8

    static let minTokensForOverlapMatch = 3

    static func thresholds(for category: Category) -> (overlap: Double, containment: Double, minTokens: Int) {
        switch category {
        case .injury, .goal:
            return (0.85, 0.80, 5)
        case .physiology:
            return (0.75, 0.70, 4)
        case .preference, .schedule, .other:
            return (0.65, 0.65, 3)
        }
    }

    static func isNearDuplicate(_ a: String, _ b: String, category: Category) -> Bool {
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        let (shorter, longer) = a.count <= b.count ? (a, b) : (b, a)
        let t = thresholds(for: category)

        if longer.contains(shorter), Double(shorter.count) / Double(longer.count) >= t.containment {
            return true
        }
        return hasDuplicateTokenOverlap(a, b, minTokens: t.minTokens, overlapThreshold: t.overlap)
    }

    static func isNearDuplicate(_ a: String, _ b: String) -> Bool {
        isNearDuplicate(a, b, category: .other)
    }

    static func hasDuplicateTokenOverlap(_ a: String, _ b: String,
                                         minTokens: Int = minTokensForOverlapMatch,
                                         overlapThreshold: Double = duplicateTokenOverlap) -> Bool {
        let ta = tokens(a), tb = tokens(b)
        guard ta.count >= minTokens, tb.count >= minTokens else { return false }
        let shared = ta.intersection(tb).count
        let smaller = min(ta.count, tb.count)
        return Double(shared) / Double(smaller) >= overlapThreshold
    }

    private func saveFacts() {
        if let data = try? JSONEncoder().encode(facts) { d.set(data, forKey: Self.factsKey) }
    }
}
