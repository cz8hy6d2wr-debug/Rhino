import Foundation

public enum CaffeineDecay {

    public static let defaultHalfLifeHours = 5.5

    public static func fractionRemaining(hoursElapsed: Double,
                                         halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        guard halfLifeHours > 0 else { return 0 }
        let t = max(0, hoursElapsed)
        return pow(0.5, t / halfLifeHours)
    }

    public static func remainingMg(doseMg: Double, hoursElapsed: Double,
                                   halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        max(0, doseMg) * fractionRemaining(hoursElapsed: hoursElapsed, halfLifeHours: halfLifeHours)
    }

    public static func totalRemainingMg(_ intakes: [(doseMg: Double, hoursElapsed: Double)],
                                        halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        intakes.reduce(0) { $0 + remainingMg(doseMg: $1.doseMg, hoursElapsed: $1.hoursElapsed,
                                             halfLifeHours: halfLifeHours) }
    }

    public static func hoursUntilFraction(_ fraction: Double,
                                          halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        guard fraction > 0, fraction < 1, halfLifeHours > 0 else { return 0 }

        return halfLifeHours * (log(fraction) / log(0.5))
    }

    public static func isStillActive(hoursElapsed: Double,
                                     threshold: Double = 0.25,
                                     halfLifeHours: Double = defaultHalfLifeHours) -> Bool {
        fractionRemaining(hoursElapsed: hoursElapsed, halfLifeHours: halfLifeHours) > threshold
    }

    public static let defaultBedtimeResidual = 0.25

    public static func cutoffLeadHours(targetResidualFraction: Double = defaultBedtimeResidual,
                                       halfLifeHours: Double = defaultHalfLifeHours) -> Double {
        hoursUntilFraction(targetResidualFraction, halfLifeHours: halfLifeHours)
    }

    public static func cutoffMinutesSinceMidnight(bedtimeMinutes: Int,
                                                  targetResidualFraction: Double = defaultBedtimeResidual,
                                                  halfLifeHours: Double = defaultHalfLifeHours) -> Int {
        let leadMin = Int(cutoffLeadHours(targetResidualFraction: targetResidualFraction,
                                          halfLifeHours: halfLifeHours) * 60)
        let raw = bedtimeMinutes - leadMin
        return ((raw % 1440) + 1440) % 1440
    }

    public static func isPastCutoff(intakeMinutes: Int,
                                    bedtimeMinutes: Int,
                                    targetResidualFraction: Double = defaultBedtimeResidual,
                                    halfLifeHours: Double = defaultHalfLifeHours) -> Bool {
        let leadMin = Int(cutoffLeadHours(targetResidualFraction: targetResidualFraction,
                                          halfLifeHours: halfLifeHours) * 60)

        return intakeMinutes > (bedtimeMinutes - leadMin)
    }
}

public struct CaffeineIntake: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID

    public let at: Date

    public let mg: Double?

    public let externalId: String?

    public var isImported: Bool { externalId != nil }

    public init(id: UUID = UUID(), at: Date, mg: Double? = nil, externalId: String? = nil) {
        self.id = id; self.at = at; self.mg = mg; self.externalId = externalId
    }
}

public struct CaffeineActiveEstimate: Equatable, Sendable {

    public let activeIntakeCount: Int

    public let totalRemainingMg: Double?

    public let hoursSinceMostRecentActive: Double?

    public var hasActive: Bool { activeIntakeCount > 0 }

    public init(activeIntakeCount: Int, totalRemainingMg: Double?, hoursSinceMostRecentActive: Double?) {
        self.activeIntakeCount = activeIntakeCount
        self.totalRemainingMg = totalRemainingMg
        self.hoursSinceMostRecentActive = hoursSinceMostRecentActive
    }

    public static func compute(intakes: [CaffeineIntake], now: Date = Date(),
                               halfLifeHours: Double = CaffeineDecay.defaultHalfLifeHours,
                               activeThreshold: Double = 0.25) -> CaffeineActiveEstimate {
        var activeCount = 0
        var mgSum = 0.0
        var anyMg = false
        var mostRecentActiveHours: Double?

        for intake in intakes {
            let hours = now.timeIntervalSince(intake.at) / 3600.0

            guard hours >= 0,
                  CaffeineDecay.isStillActive(hoursElapsed: hours, threshold: activeThreshold,
                                              halfLifeHours: halfLifeHours) else { continue }
            activeCount += 1
            if let mg = intake.mg {
                mgSum += CaffeineDecay.remainingMg(doseMg: mg, hoursElapsed: hours, halfLifeHours: halfLifeHours)
                anyMg = true
            }
            if mostRecentActiveHours == nil || hours < mostRecentActiveHours! {
                mostRecentActiveHours = hours
            }
        }
        return CaffeineActiveEstimate(activeIntakeCount: activeCount,
                                      totalRemainingMg: anyMg ? mgSum : nil,
                                      hoursSinceMostRecentActive: mostRecentActiveHours)
    }
}

@MainActor
public final class CaffeineLogStore: ObservableObject {

    public static let shared = CaffeineLogStore()

    @Published public private(set) var intakes: [CaffeineIntake] {
        didSet {
            save()
            if oldValue != intakes { onChange?(oldValue, intakes, LogBook.source) }
        }
    }

    var onChange: ((_ old: [CaffeineIntake], _ new: [CaffeineIntake], _ source: LogBook.Source) -> Void)?

    private let d: UserDefaults
    private let now: () -> Date
    private static let key = "caffeine.intakes"

    static let retentionHours = 48.0

    public init(defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }) {
        self.d = defaults
        self.now = now
        let loaded = (try? JSONDecoder().decode([CaffeineIntake].self,
                                                from: d.data(forKey: Self.key) ?? Data())) ?? []
        let cutoff = now().addingTimeInterval(-Self.retentionHours * 3600)
        self.intakes = loaded
            .filter { $0.at >= cutoff }
            .sorted { $0.at > $1.at }
    }

    public func log(at date: Date, mg: Double? = nil) {

        let cleanMg: Double? = {
            guard let mg, mg.isFinite, mg > 0 else { return nil }
            return min(mg, 2000)
        }()
        intakes = ([CaffeineIntake(at: date, mg: cleanMg)] + intakes).sorted { $0.at > $1.at }
    }

    public func replaceImported(_ imported: [CaffeineIntake]) {
        let manual = intakes.filter { !$0.isImported }
        let next = (manual + imported).sorted { $0.at > $1.at }

        if next != intakes { intakes = next }
    }

    public func remove(_ id: UUID) {
        guard let hit = intakes.first(where: { $0.id == id }), !hit.isImported else { return }
        intakes = intakes.filter { $0.id != id }
    }

    public func update(_ id: UUID, at: Date, mg: Double?) {
        guard let hit = intakes.first(where: { $0.id == id }), !hit.isImported else { return }
        intakes = intakes.map { $0.id == id ? CaffeineIntake(id: id, at: at, mg: mg) : $0 }.sorted { $0.at > $1.at }
    }

    public func clearAll() {
        intakes = intakes.filter { $0.isImported }
    }

    public func estimate(halfLifeHours: Double = CaffeineDecay.defaultHalfLifeHours)
        -> CaffeineActiveEstimate {
        CaffeineActiveEstimate.compute(intakes: intakes, now: now(), halfLifeHours: halfLifeHours)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(intakes) { d.set(data, forKey: Self.key) }
    }
}
