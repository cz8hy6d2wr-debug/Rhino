#if os(iOS)
import Foundation
import HealthKit
import WhoopStore

extension HealthKitBridge {

    static let foodTypes: [(Nutrient, HKQuantityTypeIdentifier, HKUnit)] = [
        (.energy, .dietaryEnergyConsumed, .kilocalorie()),
        (.protein, .dietaryProtein, .gram()), (.carbs, .dietaryCarbohydrates, .gram()),
        (.fat, .dietaryFatTotal, .gram()), (.fiber, .dietaryFiber, .gram()), (.sugar, .dietarySugar, .gram()),
        (.saturatedFat, .dietaryFatSaturated, .gram()), (.monoFat, .dietaryFatMonounsaturated, .gram()),
        (.polyFat, .dietaryFatPolyunsaturated, .gram()),
        (.cholesterol, .dietaryCholesterol, .gramUnit(with: .milli)),
        (.sodium, .dietarySodium, .gramUnit(with: .milli)), (.potassium, .dietaryPotassium, .gramUnit(with: .milli)),
        (.calcium, .dietaryCalcium, .gramUnit(with: .milli)), (.iron, .dietaryIron, .gramUnit(with: .milli)),
        (.magnesium, .dietaryMagnesium, .gramUnit(with: .milli)), (.zinc, .dietaryZinc, .gramUnit(with: .milli)),
        (.phosphorus, .dietaryPhosphorus, .gramUnit(with: .milli)), (.chloride, .dietaryChloride, .gramUnit(with: .milli)),
        (.copper, .dietaryCopper, .gramUnit(with: .milli)), (.manganese, .dietaryManganese, .gramUnit(with: .milli)),
        (.selenium, .dietarySelenium, .gramUnit(with: .micro)), (.iodine, .dietaryIodine, .gramUnit(with: .micro)),
        (.chromium, .dietaryChromium, .gramUnit(with: .micro)), (.molybdenum, .dietaryMolybdenum, .gramUnit(with: .micro)),
        (.vitaminA, .dietaryVitaminA, .gramUnit(with: .micro)), (.vitaminC, .dietaryVitaminC, .gramUnit(with: .milli)),
        (.vitaminD, .dietaryVitaminD, .gramUnit(with: .micro)), (.vitaminE, .dietaryVitaminE, .gramUnit(with: .milli)),
        (.vitaminK, .dietaryVitaminK, .gramUnit(with: .micro)), (.thiamin, .dietaryThiamin, .gramUnit(with: .milli)),
        (.riboflavin, .dietaryRiboflavin, .gramUnit(with: .milli)), (.niacin, .dietaryNiacin, .gramUnit(with: .milli)),
        (.pantothenicAcid, .dietaryPantothenicAcid, .gramUnit(with: .milli)),
        (.vitaminB6, .dietaryVitaminB6, .gramUnit(with: .milli)), (.biotin, .dietaryBiotin, .gramUnit(with: .micro)),
        (.folate, .dietaryFolate, .gramUnit(with: .micro)), (.vitaminB12, .dietaryVitaminB12, .gramUnit(with: .micro)),
    ]

    static let foodWindowDays = 4

    func syncFood(repo: Repository) async {
        guard let energy = HKQuantityType.quantityType(forIdentifier: .dietaryEnergyConsumed),
              store.authorizationStatus(for: energy) == .sharingAuthorized,
              let correlation = HKObjectType.correlationType(forIdentifier: .food) else { return }
        let now = Date()
        let from = Calendar.current.startOfDay(for: now.addingTimeInterval(-Double(Self.foodWindowDays) * 86_400))
        let to = now.addingTimeInterval(36 * 3600)

        let ours = HKQuery.predicateForObjects(from: HKSource.default())
        let window = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [ours, window])
        _ = try? await store.deleteObjects(of: correlation, predicate: mine)
        for (_, id, _) in Self.foodTypes {
            guard let type = HKQuantityType.quantityType(forIdentifier: id),
                  store.authorizationStatus(for: type) == .sharingAuthorized else { continue }
            _ = try? await store.deleteObjects(of: type, predicate: mine)
        }

        let fromDay = Repository.localDayKey(from.addingTimeInterval(-86_400))
        let toDay = Repository.localDayKey(to)
        let days = await repo.foodDays(from: fromDay, to: toDay)
        var objects: [HKObject] = []
        for day in days.values {
            for (entry, food) in day.foods {

                guard let start = entry.start, !OtherAppMeals.isImported(entry.id) else { continue }
                let at = Date(timeIntervalSince1970: TimeInterval(start))
                guard at >= from, at < to else { continue }
                if let made = foodEntry(food, at: at, type: correlation) { objects.append(made) }
            }
        }
        guard !objects.isEmpty else { return }
        try? await store.save(objects)
    }

    func syncWater(repo: Repository) async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .dietaryWater),
              store.authorizationStatus(for: type) == .sharingAuthorized else { return }
        let now = Date()
        let from = Calendar.current.startOfDay(for: now.addingTimeInterval(-Double(Self.foodWindowDays) * 86_400))
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: from, end: now.addingTimeInterval(36 * 3600), options: []),
        ])

        var entries: [HydrationEntry] = []
        var day = from.addingTimeInterval(-86_400)
        while day <= now.addingTimeInterval(86_400) {
            entries += repo.hydrationEntries(day: Repository.localDayKey(day))
            day = day.addingTimeInterval(86_400)
        }
        let samples = Self.waterSamples(entries, from: from, type: type)
        _ = try? await store.deleteObjects(of: type, predicate: mine)
        guard !samples.isEmpty else { return }
        try? await store.save(samples)
    }

    nonisolated static func waterSamples(_ entries: [HydrationEntry], from: Date, type: HKQuantityType) -> [HKQuantitySample] {
        var seen = Set<UUID>()
        return entries.compactMap { entry in
            guard entry.loggedAt >= from, entry.creditedMl > 0, seen.insert(entry.id).inserted else { return nil }
            return HKQuantitySample(type: type, quantity: .init(unit: .literUnit(with: .milli), doubleValue: entry.creditedMl),
                                    start: entry.loggedAt, end: entry.loggedAt,
                                    metadata: [HKMetadataKeyExternalUUID: "noop:water:\(entry.id.uuidString)",
                                               originMetadataKey: originMetadataValue])
        }
    }

    private func foodEntry(_ food: FoodLogRow, at: Date, type: HKCorrelationType) -> HKCorrelation? {
        let meta: [String: Any] = [HKMetadataKeyFoodType: food.name,
                                   HKMetadataKeyExternalUUID: "noop:food:\(food.id)",
                                   Self.originMetadataKey: Self.originMetadataValue]
        var samples = Set<HKSample>()
        for (nutrient, id, unit) in Self.foodTypes {
            guard let value = food.nutrients[nutrient], value > 0,
                  let qType = HKQuantityType.quantityType(forIdentifier: id),
                  store.authorizationStatus(for: qType) == .sharingAuthorized else { continue }
            samples.insert(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: value),
                                            start: at, end: at, metadata: meta))
        }
        guard !samples.isEmpty else { return nil }
        return HKCorrelation(type: type, start: at, end: at, objects: samples, metadata: meta)
    }
}
#endif
