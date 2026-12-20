import Foundation
import WhoopStore

@MainActor
enum NoopProfileWeight {
    static func sync(repo: Repository, profile: ProfileStore) async {
        guard let store = await repo.storeHandle() else { return }
        let logged = (try? await store.bodyMeasurements(deviceId: repo.deviceId)) ?? []
        let rows = await NoopFitnessBodyScreen.mergingHealth(logged, store: store)
        guard let reading = newest(rows) else { return }
        profile.adoptWeight(kg: reading.value)
    }

    nonisolated static let healthWindowDays = 7

    static func writeToHealth(repo: Repository, health: HealthKitBridge, profile: ProfileStore) async {
        guard let store = await repo.storeHandle() else { return }
        let since = Calendar.current.startOfDay(for: Date().addingTimeInterval(-Double(healthWindowDays - 1) * 86_400))
        let logged = (try? await store.bodyMeasurements(deviceId: repo.deviceId)) ?? []
        let person = NoopScaleData.Person(age: profile.age, male: profile.sex.lowercased().hasPrefix("m"),
                                          heightCm: profile.heightCm)
        try? await health.writeWeighIns(healthSamples(logged, since: since, person: person), since: since)
    }

    struct HealthSample: Equatable {
        enum Kind: String, CaseIterable { case weight = "bodyMass", bodyFat = "bodyFatPercentage",
                                                leanMass = "leanBodyMass", bmi = "bodyMassIndex" }
        struct Scale: Equatable { let manufacturer: String; let model: String }
        let kind: Kind
        let rowId: String
        let ts: Int

        let value: Double

        let scale: Scale?

        let userEntered: Bool
    }

    static func healthSamples(_ rows: [BodyMeasurementRow], since: Date, person: NoopScaleData.Person) -> [HealthSample] {
        var out: [HealthSample] = []
        for row in healthWeighIns(rows, since: since) {
            let reading = NoopScaleData.healthReading(row, person: person)
            let scale = reading?.scale
            out.append(.init(kind: .weight, rowId: row.id, ts: row.ts, value: row.value, scale: scale,
                             userEntered: reading == nil))
            if person.heightCm > 50 {
                let bmi = row.value / pow(person.heightCm / 100, 2)
                out.append(.init(kind: .bmi, rowId: row.id, ts: row.ts, value: (bmi * 10).rounded() / 10,
                                 scale: scale, userEntered: false))
            }
            guard let c = reading?.composition else { continue }
            if let fat = c.bodyFatPercent, (2...75).contains(fat) {
                out.append(.init(kind: .bodyFat, rowId: row.id, ts: row.ts, value: (fat * 10).rounded() / 10,
                                 scale: scale, userEntered: false))
            }
            if let lean = c.fatFreeMassKg, lean > 10, lean < row.value {
                out.append(.init(kind: .leanMass, rowId: row.id, ts: row.ts, value: (lean * 10).rounded() / 10,
                                 scale: scale, userEntered: false))
            }
        }
        let start = Int(since.timeIntervalSince1970)
        for row in rows where row.kind == .bodyFat && !isFromOutside(row) && row.ts >= start && (2...75).contains(row.value) {
            out.append(.init(kind: .bodyFat, rowId: row.id, ts: row.ts, value: row.value, scale: nil, userEntered: true))
        }
        return out
    }

    nonisolated static func healthWeighIns(_ rows: [BodyMeasurementRow], since: Date) -> [BodyMeasurementRow] {
        rows.filter { $0.kind == .weight && $0.value > 10 && $0.value < 400 && !isFromOutside($0)
                      && $0.ts >= Int(since.timeIntervalSince1970) }
    }

    nonisolated static func newest(_ rows: [BodyMeasurementRow]) -> BodyMeasurementRow? {
        rows.filter { $0.kind == .weight && $0.value > 10 && $0.value < 400 }.max { $0.ts < $1.ts }
    }

    nonisolated static func isFromOutside(_ row: BodyMeasurementRow) -> Bool {
        row.id.hasPrefix(NoopFitnessBodyScreen.healthPrefix) || row.id.hasPrefix("hevy-")
    }
}
