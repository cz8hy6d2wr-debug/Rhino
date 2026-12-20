import Foundation
import WhoopStore
import StrandAnalytics

@MainActor
enum NutritionNow {
    struct Snapshot: Equatable {
        var day: String
        var targets: NutritionTargets
        var eaten: Nutrients
        var burnedToday: Double?

        var kcalLeft: Double { targets.calories - (eaten[.energy] ?? eaten.energyFromMacros) }
        var proteinLeft: Double { targets.protein - (eaten[.protein] ?? 0) }
        var fraction: Double { targets.calories > 0 ? (eaten[.energy] ?? eaten.energyFromMacros) / targets.calories : 0 }
    }

    static func person(_ profile: ProfileStore) -> UserProfile {
        UserProfile(weightKg: profile.weightKg, heightCm: profile.heightCm, age: Double(profile.age), sex: profile.sex,
                    stepTicksPerStep: profile.stepTicksPerStep)
    }

    static func maintenance(repo: Repository) async -> MaintenanceModel.Estimate? {
        await NoopMaintenance.today(repo: repo, profile: ProfileStore.persistedUserProfile).estimate
    }

    static func targets(repo: Repository, profile: ProfileStore, day: String, goals: NutritionGoals,
                        maintenance: MaintenanceModel.Estimate? = nil) -> (targets: NutritionTargets, burnedToday: Double?) {
        let person = person(profile)
        let now = Date()
        let summary = NoopCycleDay.energy(days: repo.days, key: day, profile: person, now: now,
                                          sources: repo.energySources)
        let cal = Calendar.current
        let start = NoopCycleDay.date(day) ?? now
        let past: [DailyEnergySummary?] = (1...14).reversed().map { back in
            guard let d = cal.date(byAdding: .day, value: -back, to: start) else { return nil }
            return NoopCycleDay.energy(days: repo.days, key: Repository.localDayKey(d), profile: person, now: now,
                                       isPast: true, sources: repo.energySources)
        }
        var targets = NutritionTargets.make(goals: goals, burned: past.map { $0?.totalBurnedSoFar }, bmr24h: summary.estimatedBMR24h,
                                            weightKg: profile.weightKg, activeToday: summary.activeBurnedSoFar,
                                            activeHistory: past.map { $0?.activeBurnedSoFar },
                                            model: maintenance ?? NoopMaintenance.kept,
                                            allowsDeficit: WeightPlanForecast.allowsDeficit(weightKg: profile.weightKg,
                                                heightCm: profile.heightCm, ageYears: profile.age),
                                            weekday: cal.component(.weekday, from: start), day: day)

        targets.water = Double(HydrationEngine.need(body: .init(age: Double(profile.age), sex: profile.sex,
                                                                 weightKg: profile.weightKg),
                                                    pal: nil, weather: nil).totalML)
        return (targets, summary.totalBurnedSoFar)
    }

    static func snapshot(repo: Repository, profile: ProfileStore) async -> Snapshot {
        let day = NoopCycleDay.today(repo)
        let made = targets(repo: repo, profile: profile, day: day, goals: NutritionGoals.load(),
                           maintenance: await maintenance(repo: repo))
        var withWater = made.targets
        withWater.water = await repo.hydrationNeed(day: day, sex: profile.sex)
        let food = await repo.foodDay(day)
        return Snapshot(day: day, targets: withWater, eaten: food.total, burnedToday: made.burnedToday)
    }
}
