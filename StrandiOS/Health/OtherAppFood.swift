#if os(iOS)
import Foundation
import HealthKit
import WhoopStore

enum OtherAppFood {
    private static let store = HKHealthStore()

    static let windowDays = 61
    nonisolated(unsafe) private static var lastRead: Date?

    private static let askedKey = "noop.otherAppFood.asked"

    private static var types: [(Nutrient, HKQuantityType, HKUnit)] {
        HealthKitBridge.foodTypes.compactMap { n, id, unit in HKQuantityType.quantityType(forIdentifier: id).map { (n, $0, unit) } }
    }

    static func askAccess() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: Set(types.map(\.1)))
            UserDefaults.standard.setIfChanged(true, forKey: askedKey)
        } catch {}
    }

    static func refresh(repo: Repository, force: Bool = false, now: Date = Date()) async {
        guard UserDefaults.standard.bool(forKey: askedKey) else { return }
        if !force, let lastRead, now.timeIntervalSince(lastRead) < 300 { return }
        lastRead = now
        let from = Calendar.current.startOfDay(for: now.addingTimeInterval(-Double(windowDays) * 86_400))
        guard let samples = await read(from: from, to: now) else { return }
        await repo.replaceOtherAppMeals(OtherAppMeals.group(samples), from: Repository.localDayKey(from),
                                        to: Repository.localDayKey(now))
    }

    private static func read(from: Date, to: Date) async -> [OtherAppMeals.Sample]? {
        guard let foodType = HKObjectType.correlationType(forIdentifier: .food) else { return nil }
        let window = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate),
            HealthKitBridge.notNoopAuthored,
        ])

        var mealOf: [UUID: (id: String, name: String?)] = [:]
        let entries: [HKCorrelation] = await withCheckedContinuation { cont in
            let q = HKCorrelationQuery(type: foodType, predicate: window, samplePredicates: nil) { _, found, _ in
                cont.resume(returning: found ?? [])
            }
            store.execute(q)
        }
        for entry in entries {
            let name = entry.metadata?[HKMetadataKeyFoodType] as? String
            for object in entry.objects { mealOf[object.uuid] = (entry.uuid.uuidString, name) }
        }
        var out: [OtherAppMeals.Sample] = []
        for (nutrient, type, unit) in types {
            let found: [HKQuantitySample]? = await withCheckedContinuation { cont in
                let q = HKSampleQuery(sampleType: type, predicate: window, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: nil) { _, found, error in
                    cont.resume(returning: error == nil ? (found as? [HKQuantitySample]) : nil)
                }
                store.execute(q)
            }

            guard let found else { if nutrient == .energy { return nil } else { continue } }
            for s in found {
                let bevel = s.metadata?[OtherAppMeals.bevelMealKey].map { "\($0)" }
                let entry = mealOf[s.uuid]
                out.append(OtherAppMeals.Sample(start: Int(s.startDate.timeIntervalSince1970), nutrient: nutrient,
                                                value: s.quantity.doubleValue(for: unit),
                                                app: s.sourceRevision.source.name, meal: bevel ?? entry?.id,
                                                name: entry?.name ?? s.metadata?[HKMetadataKeyFoodType] as? String,
                                                id: s.uuid.uuidString))
            }
        }
        return out
    }
}
#endif
