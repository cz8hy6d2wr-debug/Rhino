#if OURA_CLOUD_IMPORT
import Foundation
import StrandImport
import WhoopStore

struct OuraSyncResult {
    var days: [WearableDailyRow]
    var sleepPeriods: [OuraSleepPeriod]
    var extras: [OuraDailyExtra]
    var workouts: [OuraWorkout]
    var heartRate: [OuraHRPoint]
    var rawPages: [OuraRawRow]
    var ringModel: String?

    init(days: [WearableDailyRow] = [], sleepPeriods: [OuraSleepPeriod] = [], extras: [OuraDailyExtra] = [],
         workouts: [OuraWorkout] = [], heartRate: [OuraHRPoint] = [], rawPages: [OuraRawRow] = [],
         ringModel: String? = nil) {
        self.days = days; self.sleepPeriods = sleepPeriods; self.extras = extras
        self.workouts = workouts; self.heartRate = heartRate; self.rawPages = rawPages; self.ringModel = ringModel
    }
}

struct OuraSyncSummary: Equatable {
    var days = 0, sleeps = 0, workouts = 0, hrSamples = 0, metricPoints = 0, rawPages = 0
    var skippedEndpoints: [String] = []
}
#endif
