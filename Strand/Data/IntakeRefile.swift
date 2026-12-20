import Foundation
import WhoopStore

extension Repository {

    private static let refiledNightKey = "noop.intake.refiledNightEnd"
    private static var refiling = false

    func refileIntakeAfterNights() async {
        guard !Self.refiling, let night = sleeps.max(by: { $0.endTs < $1.endTs }) else { return }
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: Self.refiledNightKey) != night.endTs else { return }
        Self.refiling = true
        defer { Self.refiling = false }

        let end = Date(timeIntervalSince1970: TimeInterval(night.endTs))
        let newDay = NoopCycleDay.day(for: end.addingTimeInterval(60))
        guard let newStart = NoopCycleDay.date(newDay),
              let before = Calendar.current.date(byAdding: .day, value: -1, to: newStart) else { return }
        let oldDay = Repository.localDayKey(before)
        let belongs = { (at: Date) in at > end && NoopCycleDay.day(for: at) == newDay }

        let staying = hydrationEntries(day: oldDay)
        let moving = staying.filter { belongs($0.loggedAt) && ($0.kind.sideItem == nil || $0.kind.sideItem == "coffee") }
        if !moving.isEmpty {
            await moveHydrationEntries(moving, from: oldDay, to: newDay)
        }

        if let store = await storeHandle() {
            let rows = await logEntries(day: oldDay).filter { row in
                guard row.source != LogBook.Source.health.rawValue, let start = row.start,
                      row.item == FoodLog.item || row.id.hasPrefix("caffeine-") else { return false }
                return belongs(Date(timeIntervalSince1970: TimeInterval(start)))
            }
            if !rows.isEmpty {
                _ = try? await store.upsertLogEntries(rows.map { var r = $0; r.day = newDay; return r })
                if rows.contains(where: { $0.item == FoodLog.item }) { FoodLog.changed() }
                if rows.contains(where: { $0.id.hasPrefix("caffeine-") }) {
                    for day in [oldDay, newDay] {
                        await syncLateCaffeine(day: day)
                        await resyncCoffeeJournal(day: day)
                    }
                }
            }
        }
        defaults.set(night.endTs, forKey: Self.refiledNightKey)
    }
}
