import Foundation

struct PlanProposal: Codable, Identifiable, Equatable {

    struct CompletionEvidence: Codable, Equatable {
        enum Method: String, Codable { case automatic, confirmed }

        let workoutKey: String
        let startTs: Int
        let endTs: Int
        let sport: String
        let source: String
        let durationS: Double?
        let strain: Double?
        let distanceM: Double?
        let method: Method
        let matchedAt: Date
    }

    enum Intent: String, Codable, CaseIterable {
        case rest, easy, moderate, hard, mobility

        var label: String {
            switch self {
            case .rest:     return "Rest"
            case .easy:     return "Easy"
            case .moderate: return "Moderate"
            case .hard:     return "Hard"
            case .mobility: return "Mobility"
            }
        }
    }

    enum Status: String, Codable, Equatable {

        case proposed

        case accepted

        case declined

        case modifiedByUser

        case completed

        case skipped

        case paused

        case rescheduled

        var isDecided: Bool { self != .proposed }

        var isCommitment: Bool {
            self == .accepted || self == .modifiedByUser || self == .completed || self == .rescheduled
        }
    }

    enum SkipReason: String, Codable, CaseIterable {
        case noTime, tired, pain, notFeelingIt, ill, travel

        var label: String {
            switch self {
            case .noTime:       return "No time"
            case .tired:        return "Too tired"
            case .pain:         return "Pain"
            case .notFeelingIt: return "Not feeling it"
            case .ill:          return "Ill"
            case .travel:       return "Travelling"
            }
        }

        var triggersCaution: Bool { self == .pain || self == .ill }
    }

    enum Source: String, Codable {
        case coachProposed, userCreated, userSwapped
    }

    enum EffectFeedback: String, Codable, CaseIterable {
        case helpful
        case noEffect
        case negativeEffect

        var label: String {
            switch self {
            case .helpful: return "Helpful"
            case .noEffect: return "No noticeable effect"
            case .negativeEffect: return "Felt worse"
            }
        }
    }

    let id: UUID

    var day: String

    var time: Date?

    var sport: String
    var intent: Intent

    var targetEffort: Double?

    var zone: Int?

    var durationMin: Int?

    var rationale: String
    var status: Status
    var source: Source

    var swappedFrom: String?

    var rescheduledFrom: String?
    var skipReason: SkipReason?

    var goalIds: [UUID]

    var goalId: UUID? {
        get { goalIds.first }
        set { goalIds = newValue.map { [$0] } ?? [] }
    }
    let createdAt: Date
    var decidedAt: Date?
    var effectFeedback: EffectFeedback?
    var feedbackNote: String?
    var completionEvidence: CompletionEvidence?

    var rejectedWorkoutKeys: [String]

    init(id: UUID = UUID(),
         day: String,
         time: Date? = nil,
         sport: String,
         intent: Intent,
         targetEffort: Double? = nil,
         zone: Int? = nil,
         durationMin: Int? = nil,
         rationale: String = "",
         status: Status = .proposed,
         source: Source = .coachProposed,
         swappedFrom: String? = nil,
         rescheduledFrom: String? = nil,
         skipReason: SkipReason? = nil,
         goalId: UUID? = nil,
         goalIds: [UUID]? = nil,
         createdAt: Date = Date(),
         decidedAt: Date? = nil,
         effectFeedback: EffectFeedback? = nil,
         feedbackNote: String? = nil,
         completionEvidence: CompletionEvidence? = nil,
         rejectedWorkoutKeys: [String] = []) {
        self.id = id
        self.day = day
        self.time = time
        self.sport = sport
        self.intent = intent
        self.targetEffort = targetEffort
        self.zone = zone
        self.durationMin = durationMin
        self.rationale = rationale
        self.status = status
        self.source = source
        self.swappedFrom = swappedFrom
        self.rescheduledFrom = rescheduledFrom
        self.skipReason = skipReason
        self.goalIds = Self.uniqueGoalIds(goalIds ?? goalId.map { [$0] } ?? [])
        self.createdAt = createdAt
        self.decidedAt = decidedAt
        self.effectFeedback = effectFeedback
        self.feedbackNote = feedbackNote
        self.completionEvidence = completionEvidence
        self.rejectedWorkoutKeys = rejectedWorkoutKeys
    }

    private enum CodingKeys: String, CodingKey {
        case id, day, time, sport, intent, targetEffort, zone, durationMin, rationale, status
        case source, swappedFrom, rescheduledFrom, skipReason, goalId, goalIds, createdAt, decidedAt
        case effectFeedback, feedbackNote
        case completionEvidence, rejectedWorkoutKeys
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? ""
        time = try c.decodeIfPresent(Date.self, forKey: .time)
        sport = try c.decodeIfPresent(String.self, forKey: .sport) ?? ""
        intent = try c.decodeIfPresent(Intent.self, forKey: .intent) ?? .easy
        targetEffort = try c.decodeIfPresent(Double.self, forKey: .targetEffort)
        zone = try c.decodeIfPresent(Int.self, forKey: .zone)
        durationMin = try c.decodeIfPresent(Int.self, forKey: .durationMin)
        rationale = try c.decodeIfPresent(String.self, forKey: .rationale) ?? ""
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .proposed
        source = try c.decodeIfPresent(Source.self, forKey: .source) ?? .coachProposed
        swappedFrom = try c.decodeIfPresent(String.self, forKey: .swappedFrom)
        rescheduledFrom = try c.decodeIfPresent(String.self, forKey: .rescheduledFrom)
        skipReason = try c.decodeIfPresent(SkipReason.self, forKey: .skipReason)
        let modern = try c.decodeIfPresent([UUID].self, forKey: .goalIds)
        let legacy = try c.decodeIfPresent(UUID.self, forKey: .goalId)
        goalIds = Self.uniqueGoalIds(modern ?? legacy.map { [$0] } ?? [])
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        decidedAt = try c.decodeIfPresent(Date.self, forKey: .decidedAt)
        effectFeedback = try c.decodeIfPresent(EffectFeedback.self, forKey: .effectFeedback)
        feedbackNote = try c.decodeIfPresent(String.self, forKey: .feedbackNote)
        completionEvidence = try c.decodeIfPresent(CompletionEvidence.self, forKey: .completionEvidence)
        rejectedWorkoutKeys = try c.decodeIfPresent([String].self, forKey: .rejectedWorkoutKeys) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(day, forKey: .day)
        try c.encodeIfPresent(time, forKey: .time)
        try c.encode(sport, forKey: .sport)
        try c.encode(intent, forKey: .intent)
        try c.encodeIfPresent(targetEffort, forKey: .targetEffort)
        try c.encodeIfPresent(zone, forKey: .zone)
        try c.encodeIfPresent(durationMin, forKey: .durationMin)
        try c.encode(rationale, forKey: .rationale)
        try c.encode(status, forKey: .status)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(swappedFrom, forKey: .swappedFrom)
        try c.encodeIfPresent(rescheduledFrom, forKey: .rescheduledFrom)
        try c.encodeIfPresent(skipReason, forKey: .skipReason)
        try c.encode(goalIds, forKey: .goalIds)
        try c.encodeIfPresent(goalIds.first, forKey: .goalId)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(decidedAt, forKey: .decidedAt)
        try c.encodeIfPresent(effectFeedback, forKey: .effectFeedback)
        try c.encodeIfPresent(feedbackNote, forKey: .feedbackNote)
        try c.encodeIfPresent(completionEvidence, forKey: .completionEvidence)
        try c.encode(rejectedWorkoutKeys, forKey: .rejectedWorkoutKeys)
    }

    func serves(_ goalId: UUID) -> Bool { goalIds.contains(goalId) }

    private static func uniqueGoalIds(_ values: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return values.filter { seen.insert($0).inserted }
    }

    func summary() -> String {
        var s = "\(sport) (\(intent.rawValue))"
        if let durationMin { s += ", \(durationMin) min" }
        if let zone { s += " in Zone \(zone)" }
        if let time {
            let df = DateFormatter(); df.dateFormat = "HH:mm"
            s += " at \(df.string(from: time))"
        }
        if let targetEffort { s += String(format: ", target effort %.0f", targetEffort) }
        return s
    }
}

@MainActor
final class CoachPlanStore: ObservableObject {

    static let shared = CoachPlanStore()

    @Published private(set) var proposals: [PlanProposal] = [] { didSet { save() } }

    @Published private(set) var reconciliationResolutions: [PlanReconciliationResolution] = []

    static let maxProposals = 5_000

    static let declineStreakFloor = 3

    private static var fileURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("com.noopapp.noop", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("coach-plans.json")
    }

    init(loading: Bool = true) {
        guard loading else { return }
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode([PlanProposal].self, from: data) {
            proposals = decoded
        }
    }

    func proposals(forDay day: String) -> [PlanProposal] {
        proposals.filter { $0.day == day }
    }

    var pending: [PlanProposal] { proposals.filter { $0.status == .proposed } }

    func commitments(fromDay day: String) -> [PlanProposal] {
        proposals.filter { $0.status.isCommitment && $0.day >= day }
    }

    var declineStreak: Int {
        var streak = 0
        for p in proposals.filter({ $0.status.isDecided }).sorted(by: { ($0.decidedAt ?? $0.createdAt) > ($1.decidedAt ?? $1.createdAt) }) {
            if p.status == .declined { streak += 1 } else { break }
        }
        return streak
    }

    func recentCautionSkip(withinDays days: Int = 7, now: Date = Date()) -> PlanProposal? {
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 3600)
        return proposals
            .filter { $0.status == .skipped && ($0.skipReason?.triggersCaution ?? false) }
            .filter { ($0.decidedAt ?? $0.createdAt) >= cutoff }
            .max { ($0.decidedAt ?? $0.createdAt) < ($1.decidedAt ?? $1.createdAt) }
    }

    @discardableResult
    func propose(_ proposal: PlanProposal) -> Bool {
        var p = proposal
        p.status = .proposed
        p.source = .coachProposed
        let key = Self.dedupKey(day: p.day, sport: p.sport)

        if proposals.contains(where: {
            $0.status.isCommitment && Self.dedupKey(day: $0.day, sport: $0.sport) == key
        }) {
            return false
        }

        if let idx = proposals.firstIndex(where: {
            $0.status == .proposed && Self.dedupKey(day: $0.day, sport: $0.sport) == key
        }) {
            let existing = proposals[idx]
            proposals[idx] = PlanProposal(
                id: existing.id, day: p.day, time: p.time, sport: p.sport, intent: p.intent,
                targetEffort: p.targetEffort, zone: p.zone, durationMin: p.durationMin,
                rationale: p.rationale, status: .proposed,
                source: .coachProposed,
                goalIds: p.goalIds.isEmpty ? existing.goalIds : p.goalIds,
                createdAt: existing.createdAt,
                rejectedWorkoutKeys: existing.rejectedWorkoutKeys)
            return true
        }
        proposals.insert(p, at: 0)
        trim()
        return true
    }

    static func dedupKey(day: String, sport: String) -> String {
        day + "|" + sport.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func accept(_ id: UUID, at time: Date? = nil) {
        update(id) { p in
            p.status = .accepted
            p.decidedAt = Date()
            if let time { p.time = time }
        }
    }

    func decline(_ id: UUID) {
        update(id) { p in
            p.status = .declined
            p.decidedAt = Date()
        }
    }

    func swap(_ id: UUID, toSport sport: String, intent: PlanProposal.Intent? = nil, at time: Date? = nil) {
        update(id) { p in
            if p.swappedFrom == nil { p.swappedFrom = p.sport }
            p.sport = sport
            if let intent { p.intent = intent }
            if let time { p.time = time }
            p.status = .modifiedByUser
            p.source = .userSwapped
            p.decidedAt = Date()
        }
    }

    func reschedule(_ id: UUID, toDay newDay: String, at time: Date? = nil) {
        update(id) { p in
            if p.rescheduledFrom == nil { p.rescheduledFrom = p.day }
            p.day = newDay
            p.time = time
            p.status = .rescheduled
            p.decidedAt = Date()
        }
    }

    func complete(_ id: UUID, evidence: PlanProposal.CompletionEvidence? = nil) {
        update(id) { p in
            p.status = .completed
            p.decidedAt = Date()
            p.completionEvidence = evidence
        }
        reconciliationResolutions.removeAll { $0.proposalId == id }
    }

    func confirmWorkout(_ workout: PlanWorkoutReference, for id: UUID, now: Date = Date()) {
        complete(id, evidence: workout.completionEvidence(method: .confirmed, matchedAt: now))
    }

    func rejectWorkout(_ workoutKey: String, for id: UUID) {
        update(id) { proposal in
            guard !proposal.rejectedWorkoutKeys.contains(workoutKey) else { return }
            proposal.rejectedWorkoutKeys.append(workoutKey)
            if proposal.rejectedWorkoutKeys.count > 20 {
                proposal.rejectedWorkoutKeys.removeFirst(proposal.rejectedWorkoutKeys.count - 20)
            }
        }
        reconciliationResolutions.removeAll { $0.proposalId == id }
    }

    func setReconciliationResolutions(_ resolutions: [PlanReconciliationResolution]) {
        reconciliationResolutions = resolutions
    }

    func linkGoal(_ goalId: UUID?, to proposalId: UUID) {
        update(proposalId) { $0.goalId = goalId }
    }

    func linkGoals(_ goalIds: [UUID], to proposalId: UUID) {
        var seen = Set<UUID>()
        let unique = goalIds.filter { seen.insert($0).inserted }
        update(proposalId) { $0.goalIds = unique }
    }

    func recordEffect(_ id: UUID, feedback: PlanProposal.EffectFeedback, note: String? = nil) {
        update(id) { proposal in
            guard proposal.status == .completed else { return }
            proposal.effectFeedback = feedback
            let clean = note?.trimmingCharacters(in: .whitespacesAndNewlines)
            proposal.feedbackNote = clean?.isEmpty == false ? clean : nil
        }
    }

    func skip(_ id: UUID, reason: PlanProposal.SkipReason) {
        update(id) { p in
            p.status = .skipped
            p.skipReason = reason
            p.decidedAt = Date()
        }
    }

    func pause(_ id: UUID) {
        update(id) { p in
            p.status = .paused
            p.decidedAt = Date()
        }
    }

    func clearTime(_ id: UUID) {
        update(id) { p in p.time = nil }
    }

    func addUserSession(day: String, time: Date?, sport: String, intent: PlanProposal.Intent,
                        goalId: UUID? = nil, goalIds: [UUID]? = nil) {
        var p = PlanProposal(day: day, time: time, sport: sport, intent: intent,
                             status: .accepted, source: .userCreated, goalId: goalId,
                             goalIds: goalIds)
        p.decidedAt = Date()
        proposals.insert(p, at: 0)
        trim()
        PlanReminder.schedule(for: p)
    }

    func completedSessions(forGoal goalId: UUID, since dayKey: String) -> [PlanProposal] {
        proposals.filter { p in
            guard p.status == .completed else { return false }
            return p.serves(goalId) && p.day >= dayKey
        }
    }

    func remove(_ id: UUID) {
        PlanReminder.cancel(for: id)
        proposals.removeAll { $0.id == id }
    }

    func clearAll() {
        for p in proposals { PlanReminder.cancel(for: p.id) }
        proposals = []
    }

    private func update(_ id: UUID, _ mutate: (inout PlanProposal) -> Void) {
        guard let idx = proposals.firstIndex(where: { $0.id == id }) else { return }
        mutate(&proposals[idx])
        PlanReminder.schedule(for: proposals[idx])

        reconciliationResolutions.removeAll { $0.proposalId == id }
    }

    private func trim() {
        if proposals.count > Self.maxProposals {
            proposals = Array(proposals.prefix(Self.maxProposals))
        }
    }

    private func save() {
        guard !DataBackup.restoredThisRun else { return }
        guard let data = try? JSONEncoder().encode(proposals) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }
}
