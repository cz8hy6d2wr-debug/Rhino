import Foundation

@MainActor
final class CoachUsageLog: ObservableObject {

    static let shared = CoachUsageLog()

    struct Round: Equatable {

        var inputTokens = 0

        var cacheReadTokens = 0

        var cacheWriteTokens = 0
        var outputTokens = 0
    }

    struct Turn: Equatable {
        var rounds: [Round] = []

        var inputTokens: Int { rounds.reduce(0) { $0 + $1.inputTokens } }
        var cacheReadTokens: Int { rounds.reduce(0) { $0 + $1.cacheReadTokens } }
        var cacheWriteTokens: Int { rounds.reduce(0) { $0 + $1.cacheWriteTokens } }
        var outputTokens: Int { rounds.reduce(0) { $0 + $1.outputTokens } }

        mutating func accumulate(_ round: Round) {
            guard var first = rounds.first else { rounds = [round]; return }
            first.inputTokens += round.inputTokens
            first.cacheReadTokens += round.cacheReadTokens
            first.cacheWriteTokens += round.cacheWriteTokens
            first.outputTokens += round.outputTokens
            rounds = [first]
        }
    }

    @Published private(set) var lastTurn: Turn?

    @Published private(set) var sessionTotal = Turn()
    @Published private(set) var sessionQuestionCount = 0

    @Published private(set) var dayTotal = Turn()
    @Published private(set) var dayQuestionCount = 0

    private var current = Turn()

    var muted = false

    private static let dayTotalKey = "ai.usage.dayTotal"
    private static let dayTotalDayKey = "ai.usage.dayTotalDay"

    init() {
        restoreDayTotalIfCurrent()
    }

    func beginTurn() {
        guard !muted else { return }
        current = Turn()
        sessionQuestionCount += 1
        rollDayTotalIfNeeded()
        dayQuestionCount += 1
        persistDayTotal()
    }

    func record(_ round: Round) {
        guard !muted else { return }
        current.rounds.append(round)
        lastTurn = current
        sessionTotal.accumulate(round)
        dayTotal.accumulate(round)
        persistDayTotal()
    }

    private func rollDayTotalIfNeeded() {
        let today = Repository.logicalDayKey(Date())
        guard UserDefaults.standard.string(forKey: Self.dayTotalDayKey) != today else { return }
        dayTotal = Turn()
        dayQuestionCount = 0
    }

    private func restoreDayTotalIfCurrent() {
        let today = Repository.logicalDayKey(Date())
        guard UserDefaults.standard.string(forKey: Self.dayTotalDayKey) == today,
              let data = UserDefaults.standard.data(forKey: Self.dayTotalKey),
              let stored = try? JSONDecoder().decode(StoredTotals.self, from: data) else { return }
        dayTotal = Turn(rounds: [Round(inputTokens: stored.inputTokens, cacheReadTokens: stored.cacheReadTokens,
                                        cacheWriteTokens: stored.cacheWriteTokens, outputTokens: stored.outputTokens)])
        dayQuestionCount = stored.questionCount
    }

    private func persistDayTotal() {
        UserDefaults.standard.set(Repository.logicalDayKey(Date()), forKey: Self.dayTotalDayKey)
        let stored = StoredTotals(inputTokens: dayTotal.inputTokens, cacheReadTokens: dayTotal.cacheReadTokens,
                                   cacheWriteTokens: dayTotal.cacheWriteTokens, outputTokens: dayTotal.outputTokens,
                                   questionCount: dayQuestionCount)
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.dayTotalKey)
        }
    }

    private struct StoredTotals: Codable {
        var inputTokens = 0
        var cacheReadTokens = 0
        var cacheWriteTokens = 0
        var outputTokens = 0
        var questionCount = 0
    }

    nonisolated static func beginTurnFromProvider() async {
        await MainActor.run { shared.beginTurn() }
    }

    nonisolated static func recordFromProvider(_ round: Round) async {
        await MainActor.run { shared.record(round) }
    }

    nonisolated static func cacheVerdict(for turn: Turn) -> String {
        if turn.cacheReadTokens > 0 {
            return "Cache hit — \(turn.cacheReadTokens) tokens served from cache at about a tenth of the price."
        }
        if turn.cacheWriteTokens > 0 {
            return "Cache written (\(turn.cacheWriteTokens) tokens), not read yet. The next question in this "
                + "chat should read it back."
        }
        return "No caching. The cached part of this request is likely shorter than the minimum your model "
            + "requires, so the cache never engaged. Nothing is broken and nothing extra was charged — "
            + "there is just no saving."
    }

    nonisolated static func summaryLine(for turn: Turn) -> String {
        let n = turn.rounds.count
        return "\(n) request\(n == 1 ? "" : "s") · \(turn.inputTokens) in · "
            + "\(turn.cacheReadTokens) cached · \(turn.outputTokens) out"
    }

    nonisolated static func cumulativeSummaryLine(for turn: Turn, questionCount: Int) -> String {
        "\(questionCount) question\(questionCount == 1 ? "" : "s") · \(turn.inputTokens) in · "
            + "\(turn.cacheReadTokens) cached · \(turn.outputTokens) out"
    }
}
