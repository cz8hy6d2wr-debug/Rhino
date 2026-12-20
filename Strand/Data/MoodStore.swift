import Foundation
import WhoopStore

enum MoodStore {

    static let moodDeviceId = "noop-mood"

    static let moodKey = "mood"

    static let scale: ClosedRange<Int> = 1...5

    static func face(for value: Int) -> String {
        switch value {
        case ...1: return "😞"
        case 2:    return "😕"
        case 3:    return "😐"
        case 4:    return "🙂"
        default:   return "😄"
        }
    }

    static func label(for value: Int) -> String {
        switch value {
        case ...1: return String(localized: "Rough")
        case 2:    return String(localized: "Low")
        case 3:    return String(localized: "Okay")
        case 4:    return String(localized: "Good")
        default:   return String(localized: "Great")
        }
    }
}

extension Repository {

    func moodSeries(days: Int = 4000) async -> [(day: String, value: Double)] {
        await series(key: MoodStore.moodKey, source: MoodStore.moodDeviceId, days: days)
    }

    func mood(day: String) async -> Int? {
        guard let store = await storeHandle() else { return nil }
        let pts = (try? await store.metricSeries(deviceId: MoodStore.moodDeviceId,
                                                 key: MoodStore.moodKey,
                                                 from: day, to: day)) ?? []
        return pts.last.map { Int($0.value.rounded()) }
    }

    func saveMood(day: String, value: Int) async {
        guard MoodStore.scale.contains(value),
              let store = await storeHandle() else { return }
        _ = try? await store.upsertMetricSeries(
            [MetricPoint(day: day, key: MoodStore.moodKey, value: Double(value))],
            deviceId: MoodStore.moodDeviceId)
        await mirrorMood(day: day, value: value)
    }

    func clearMood(day: String) async {
        guard let store = await storeHandle() else { return }
        _ = try? await store.deleteMetricSeriesPoint(deviceId: MoodStore.moodDeviceId, day: day, key: MoodStore.moodKey)
        await mirrorMood(day: day, value: nil)
    }
}
