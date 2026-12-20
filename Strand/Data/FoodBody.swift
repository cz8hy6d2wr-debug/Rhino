import Foundation
import WhoopStore
import StrandAnalytics

extension Repository {
    func foodBodyReport(kcalGoal: Double, weightKg: Double, sex: String) async -> FoodBodyReport {
        let window = 90
        let cal = Calendar.current
        let today = Date()
        guard let start = cal.date(byAdding: .day, value: -window, to: today) else { return .empty }
        let foodByDay = await foodDays(from: Repository.localDayKey(start), to: Repository.localDayKey(today))
        guard !foodByDay.isEmpty else { return .empty }
        let sleeps = await allSleepSessions(days: window + 2)

        let water = Dictionary(await hydrationHistory(days: window + 1, sex: sex).filter(\.logged)
            .map { (Repository.localDayKey($0.date), $0) }, uniquingKeysWith: { a, _ in a })
        let metrics = days

        var bedByDay: [String: Int] = [:]
        var longest: [String: Int] = [:]
        for s in sleeps {
            let began = Date(timeIntervalSince1970: TimeInterval(s.startTs))
            let hour = cal.component(.hour, from: began)
            let evening = hour >= 18 ? began : (hour < 8 ? cal.date(byAdding: .day, value: -1, to: began) : nil)
            guard let evening else { continue }
            let key = Repository.localDayKey(evening)
            let length = s.endTs - s.startTs
            if length > longest[key] ?? 0 {
                longest[key] = length
                bedByDay[key] = s.startTsAdjusted ?? s.startTs
            }
        }

        let facts: [FoodDayFacts] = foodByDay.map { day, food in
            let total = food.total
            var lateCaffeine = 0.0
            var lateSugar = 0.0
            var last: Int?
            for (entry, row) in food.foods {
                guard let ts = entry.start else { continue }
                last = max(last ?? ts, ts)
                let hour = cal.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(ts)))
                if hour >= 14 { lateCaffeine += row.nutrients[.caffeine] ?? 0 }
                if hour >= 18 { lateSugar += row.nutrients[.addedSugar] ?? 0 }
            }
            return FoodDayFacts(day: day, kcal: food.kcal, protein: total[.protein] ?? 0, fiber: total[.fiber] ?? 0,
                                alcohol: total[.alcohol] ?? 0, lateCaffeineMg: lateCaffeine, lastMealTs: last,
                                bedTs: bedByDay[day], entries: food.foods.count, lateSugarG: lateSugar,
                                waterMl: water[day]?.totalMl, waterGoalMl: Double(water[day]?.needMl ?? 0))
        }

        var outcomes: [FoodBodyOutcome: [String: Double]] = [.sleep: [:], .hrv: [:], .recovery: [:]]
        for m in metrics {
            if let v = m.totalSleepMin, v > 0 { outcomes[.sleep]?[m.day] = v }
            if let v = m.avgHrv, v > 0 { outcomes[.hrv]?[m.day] = v }
            if let v = m.recovery { outcomes[.recovery]?[m.day] = v }
        }
        return await Task.detached(priority: .utility) {
            FoodBodyEngine.report(days: facts, outcomes: outcomes, kcalGoal: kcalGoal, weightKg: weightKg)
        }.value
    }
}
