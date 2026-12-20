#if os(iOS)
import Foundation
import HealthKit
import StrandAnalytics

extension HealthKitBridge {

    func bioAgePhoneMetrics(days: Int = 30) async -> BioAge.PhoneMetrics {
        guard auth == .authorized else { return BioAge.PhoneMetrics() }

        let end = Date()
        let start = end.addingTimeInterval(-Double(days) * 86_400)

        async let vo2Max = latestValue(.vo2Max, unit: HKUnit(from: "ml/kg*min"))
        async let systolic = latestValue(.bloodPressureSystolic, unit: .millimeterOfMercury())
        async let diastolic = latestValue(.bloodPressureDiastolic, unit: .millimeterOfMercury())
        async let glucose = latestValue(.bloodGlucose,
                                        unit: HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci)))
        async let walkingHR = latestValue(.walkingHeartRateAverage, unit: HKUnit.count().unitDivided(by: .minute()))
        async let bodyFat = latestValue(.bodyFatPercentage, unit: .percent())
        async let leanMass = latestValue(.leanBodyMass, unit: .gramUnit(with: .kilo))
        async let steadiness = latestValue(.appleWalkingSteadiness, unit: .percent())
        async let asymmetry = latestValue(.walkingAsymmetryPercentage, unit: .percent())
        async let doubleSupport = latestValue(.walkingDoubleSupportPercentage, unit: .percent())
        async let ascent = latestValue(.stairAscentSpeed, unit: HKUnit.meter().unitDivided(by: .second()))
        async let descent = latestValue(.stairDescentSpeed, unit: HKUnit.meter().unitDivided(by: .second()))
        async let sixMinute = latestValue(.sixMinuteWalkTestDistance, unit: .meter())

        async let flights = dailyAverage(.flightsClimbed, unit: .count(), start: start, end: end)
        async let standHours = dailyAverage(.appleStandTime, unit: .hour(), start: start, end: end)
        async let daylight = dailyAverage(.timeInDaylight, unit: .minute(), start: start, end: end)

        let asymmetryPercent = await asymmetry.map { $0 * 100 }
        let doubleSupportPercent = await doubleSupport.map { $0 * 100 }
        let bodyFatPercent = await bodyFat.map { $0 * 100 }

        return await BioAge.PhoneMetrics(
            vo2Max: vo2Max,
            systolicBloodPressure: systolic,
            diastolicBloodPressure: diastolic,
            bloodGlucose: glucose,
            walkingHeartRateAverage: walkingHR,
            bodyFatPercentage: bodyFatPercent,
            leanBodyMass: leanMass,
            flightsClimbed: flights,
            standHours: standHours,
            sixMinuteWalkTestDistance: sixMinute,
            stairAscentSpeed: ascent,
            stairDescentSpeed: descent,
            walkingSteadiness: steadiness,
            walkingAsymmetry: asymmetryPercent,
            walkingDoubleSupport: doubleSupportPercent,
            timeInDaylight: daylight
        )
    }

    private func latestValue(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Double?, Never>) in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1,
                                      sortDescriptors: [sort]) { _, samples, _ in

                guard let sample = (samples?.first as? HKQuantitySample) else {
                    return continuation.resume(returning: nil)
                }
                continuation.resume(returning: sample.quantity.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private func dailyAverage(_ id: HKQuantityTypeIdentifier, unit: HKUnit,
                              start: Date, end: Date) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        let anchor = Calendar.current.startOfDay(for: start)
        return await withCheckedContinuation { (continuation: CheckedContinuation<Double?, Never>) in
            let query = HKStatisticsCollectionQuery(
                quantityType: type, quantitySamplePredicate: nil,
                options: .cumulativeSum, anchorDate: anchor,
                intervalComponents: DateComponents(day: 1))
            query.initialResultsHandler = { _, results, _ in
                guard let results else { return continuation.resume(returning: nil) }
                var total = 0.0
                var observedDays = 0
                results.enumerateStatistics(from: start, to: end) { statistics, _ in
                    guard let sum = statistics.sumQuantity() else { return }
                    total += sum.doubleValue(for: unit)
                    observedDays += 1
                }
                continuation.resume(returning: observedDays > 0 ? total / Double(observedDays) : nil)
            }
            store.execute(query)
        }
    }
}
#endif
