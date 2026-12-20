import Foundation

@MainActor
enum DrinkLoggingHook {
    static func install() {
        DrinkLogging.log = { raw, ml in await log(raw, ml: ml) }
    }

    static func log(_ raw: String, ml: Int?) async -> String {

        var model = AppModel.shared
        for _ in 0..<40 where model == nil {
            try? await Task.sleep(for: .milliseconds(200))
            model = AppModel.shared
        }
        guard let model else { return String(localized: "Rhino isn't ready yet. Open it once, then try again.") }
        let drink = HydrationDrink(rawValue: raw) ?? .water
        let amount = ml ?? (drink == .water ? model.repo.usualGlassMl() : drink.usualSize)
        let logged = await model.repo.logDrink(drink, ml: amount)
        guard logged.entry != nil else { return String(localized: "That didn't save. Open Rhino to try again.") }
        let day = NoopCycleDay.day()
        let total = await model.repo.hydrationCountedTotal(day: day)
        let need = await model.repo.hydrationNeed(day: day, sex: model.profile.sex)
        await WidgetPanelsPublisher.publish(from: model, force: true)

        await WaterReminders.plan(repo: model.repo, sex: model.profile.sex)
        func litres(_ ml: Double) -> String { (ml / 1000).formatted(.number.precision(.fractionLength(1))) }
        return String(localized: "Logged \(amount) ml \(drink.name.lowercased()). \(litres(total)) of \(litres(need)) L today.")
    }
}
