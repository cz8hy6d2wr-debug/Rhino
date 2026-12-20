import Foundation
import Combine
import Observation
import SwiftUI
import StrandAnalytics

@MainActor
extension Notification.Name {

    static let noopWeightRecorded = Notification.Name("noop.weightRecorded")
}

@Observable
final class ProfileStore {

    var dateOfBirth: Date {
        didSet {
            d.set(dateOfBirth, forKey: K.dateOfBirth)

            d.set(age, forKey: K.legacyAge)
        }
    }
    var sex: String { didSet { d.set(sex, forKey: K.sex) } }
    var weightKg: Double { didSet { d.set(weightKg, forKey: K.weight) } }
    var heightCm: Double { didSet { d.set(heightCm, forKey: K.height) } }

    var waistCm: Double { didSet { d.set(waistCm, forKey: K.waist) } }

    var hrMaxOverride: Int { didSet { d.set(hrMaxOverride, forKey: K.hrMax) } }

    var zonesFromResting: Bool { didSet { d.set(zonesFromResting, forKey: K.zonesFromResting) } }

    var zoneRestingFloor: Double { didSet { d.set(zoneRestingFloor, forKey: K.zoneRestingFloor) } }

    var hrMaxSource: String { didSet { d.set(hrMaxSource, forKey: K.hrMaxSource) } }

    var hrMaxMeasuredDay: String { didSet { d.set(hrMaxMeasuredDay, forKey: K.hrMaxMeasuredDay) } }

    var hrMaxDeclined: Int { didSet { d.set(hrMaxDeclined, forKey: K.hrMaxDeclined) } }

    var zoneModeRaw: String { didSet { d.set(zoneModeRaw, forKey: K.zoneMode) } }

    var zonePercentEdgesRaw: String { didSet { d.set(zonePercentEdgesRaw, forKey: K.zonePercentEdges) } }

    var zoneBpmEdgesRaw: String { didSet { d.set(zoneBpmEdgesRaw, forKey: K.zoneBpmEdges) } }

    var stepTicksPerStep: Double {
        didSet { d.set(min(max(stepTicksPerStep, 0.5), 30.0), forKey: K.stepScale) }
    }

    var stepsCalibrationCoefficient: Double { didSet { d.set(stepsCalibrationCoefficient, forKey: K.stepsCoeff) } }

    var stepsCalibrationSampleDays: Int { didSet { d.set(stepsCalibrationSampleDays, forKey: K.stepsSampleDays) } }

    var stepsCalibrationConfidence: Double { didSet { d.set(stepsCalibrationConfidence, forKey: K.stepsConfidence) } }

    var stepsCalibrationManual: Bool { didSet { d.set(stepsCalibrationManual, forKey: K.stepsManualFlag) } }

    var stepsManualCoefficient: Double { didSet { d.set(max(0, stepsManualCoefficient), forKey: K.stepsManualCoeff) } }

    var stepsHasBankedMotion: Bool { didSet { d.set(stepsHasBankedMotion, forKey: K.stepsHasMotion) } }

    var avatarImageData: Data? {
        didSet {
            if let avatarImageData { d.set(avatarImageData, forKey: K.avatar) }
            else { d.removeObject(forKey: K.avatar) }
        }
    }

    var name: String {
        didSet {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { d.removeObject(forKey: K.name) } else { d.set(trimmed, forKey: K.name) }
        }
    }

    private let d = UserDefaults.standard
    private enum K {
        static let name = "profile.name"
        static let dateOfBirth = "profile.dateOfBirth"

        static let legacyAge = "profile.age"
        static let sex = "profile.sex", weight = "profile.weightKg"
        static let height = "profile.heightCm", hrMax = "profile.hrMaxOverride"
        static let zoneMode = "profile.zoneMode"
        static let zonePercentEdges = "profile.zonePercentEdges"
        static let zoneBpmEdges = "profile.zoneBpmEdges"
        static let zonesFromResting = "profile.zonesFromResting"
        static let zoneRestingFloor = "profile.zoneRestingFloor"
        static let hrMaxSource = "profile.hrMaxSource"
        static let hrMaxMeasuredDay = "profile.hrMaxMeasuredDay"
        static let hrMaxDeclined = "profile.hrMaxDeclined"

        static let hrZoneThresholds = "profile.hrZoneThresholds"
        static let stepScale = "profile.stepTicksPerStep"
        static let waist = "profile.waistCm"
        static let stepsCoeff = "profile.stepsCalibrationCoefficient"
        static let stepsSampleDays = "profile.stepsCalibrationSampleDays"
        static let stepsConfidence = "profile.stepsCalibrationConfidence"
        static let stepsManualFlag = "profile.stepsCalibrationManual"
        static let stepsManualCoeff = "profile.stepsManualCoefficient"
        static let stepsHasMotion = "profile.stepsHasBankedMotion"
        static let avatar = "profile.avatarImageData"
    }

    init() {

        let resolvedDOB: Date
        if let dob = d.object(forKey: K.dateOfBirth) as? Date {
            resolvedDOB = dob
        } else if let legacyAge = d.object(forKey: K.legacyAge) as? Int {
            resolvedDOB = Self.dateOfBirth(forAge: legacyAge)
        } else {
            resolvedDOB = Self.dateOfBirth(forAge: 30)
        }
        dateOfBirth = resolvedDOB

        d.setIfChanged(resolvedDOB, forKey: K.dateOfBirth)
        d.setIfChanged(Self.years(from: resolvedDOB, to: Date()), forKey: K.legacyAge)
        sex = d.string(forKey: K.sex) ?? "male"
        weightKg = d.object(forKey: K.weight) as? Double ?? 75
        heightCm = d.object(forKey: K.height) as? Double ?? 178
        waistCm = d.object(forKey: K.waist) as? Double ?? 0
        hrMaxOverride = d.object(forKey: K.hrMax) as? Int ?? 0
        zonesFromResting = d.object(forKey: K.zonesFromResting) as? Bool ?? true
        zoneRestingFloor = d.object(forKey: K.zoneRestingFloor) as? Double ?? 0
        hrMaxSource = d.string(forKey: K.hrMaxSource) ?? ""
        hrMaxMeasuredDay = d.string(forKey: K.hrMaxMeasuredDay) ?? ""
        hrMaxDeclined = d.object(forKey: K.hrMaxDeclined) as? Int ?? 0
        var mode = d.string(forKey: K.zoneMode) ?? HRZoneConfig.Mode.auto.rawValue
        let percentRaw = d.string(forKey: K.zonePercentEdges) ?? ""
        var bpmRaw = d.string(forKey: K.zoneBpmEdges) ?? ""

        if mode == HRZoneConfig.Mode.auto.rawValue, percentRaw.isEmpty, bpmRaw.isEmpty,
           let imported = d.string(forKey: K.hrZoneThresholds).flatMap(HRZoneEdges.decodeValues),
           imported.count == 5 {
            bpmRaw = HRZoneEdges.encodeValues(imported)
            mode = HRZoneConfig.Mode.bpm.rawValue
        }
        zoneModeRaw = mode
        zonePercentEdgesRaw = percentRaw
        zoneBpmEdgesRaw = bpmRaw
        stepTicksPerStep = min(max(d.object(forKey: K.stepScale) as? Double ?? 1.0, 0.5), 30.0)
        stepsCalibrationCoefficient = d.object(forKey: K.stepsCoeff) as? Double ?? 0
        stepsCalibrationSampleDays = d.object(forKey: K.stepsSampleDays) as? Int ?? 0
        stepsCalibrationConfidence = d.object(forKey: K.stepsConfidence) as? Double ?? 0
        stepsCalibrationManual = d.object(forKey: K.stepsManualFlag) as? Bool ?? false
        stepsManualCoefficient = max(0, d.object(forKey: K.stepsManualCoeff) as? Double ?? 0)
        stepsHasBankedMotion = d.object(forKey: K.stepsHasMotion) as? Bool ?? false
        avatarImageData = d.data(forKey: K.avatar)
        name = d.string(forKey: K.name) ?? ""
    }

    nonisolated static var persistedWeightKg: Double {
        UserDefaults.standard.object(forKey: K.weight) as? Double ?? 75
    }

    nonisolated static var persistedUserProfile: UserProfile {
        let d = UserDefaults.standard
        let age: Int
        if let dob = d.object(forKey: K.dateOfBirth) as? Date { age = years(from: dob, to: Date()) }
        else { age = d.object(forKey: K.legacyAge) as? Int ?? 30 }
        return UserProfile(weightKg: d.object(forKey: K.weight) as? Double ?? 75,
                           heightCm: d.object(forKey: K.height) as? Double ?? 178,
                           age: Double(age), sex: d.string(forKey: K.sex) ?? "male",
                           stepTicksPerStep: min(max(d.object(forKey: K.stepScale) as? Double ?? 1.0, 0.5), 30.0))
    }

    var displayName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var avatarImage: Image? {
        guard let data = avatarImageData, let img = PlatformImage(data: data) else { return nil }
        return Image(platformImage: img)
    }

    var hasAvatar: Bool { avatarImageData != nil }

    func setAvatar(_ data: Data?) {
        guard let data else { avatarImageData = nil; return }

        avatarImageData = AvatarImage.downscaledJPEG(from: data, maxDimension: 256) ?? data
    }

    func clearAvatar() { avatarImageData = nil }

    func adoptWeight(kg: Double) {
        guard kg > 10, kg < 400, abs(kg - weightKg) > 0.005 else { return }
        weightKg = kg
    }

    var stepsManualOverride: Double? { stepsManualCoefficient > 0 ? stepsManualCoefficient : nil }

    var age: Int { Self.years(from: dateOfBirth, to: Date()) }

    nonisolated static func years(from: Date, to: Date) -> Int {
        Calendar.current.dateComponents([.year], from: from, to: to).year ?? 0
    }

    nonisolated static func dateOfBirth(forAge age: Int) -> Date {
        Calendar.current.date(byAdding: .year, value: -age, to: Date()) ?? Date()
    }

    nonisolated static var dateOfBirthRange: ClosedRange<Date> {
        dateOfBirth(forAge: 100)...dateOfBirth(forAge: 13)
    }

    var effortHRmax: Double? {
        resolvedMaxHR.bpm
    }

    var resolvedMaxHR: MaxHeartRate.Resolved {
        let level = MaxHeartRate.Level(stored: d.string(forKey: MaxHeartRate.measuredLevelKey))
        return MaxHeartRate.resolve(overrideBpm: hrMaxOverride, age: Double(age), measured: level?.bpm)
    }

    var hrMax: Int { resolvedMaxHR.wholeBpm }

    var hrZoneConfig: HRZoneConfig {
        HRZoneConfig(
            mode: HRZoneConfig.Mode(rawValue: zoneModeRaw) ?? .auto,
            percentLowerBounds: (HRZoneEdges.decodeValues(zonePercentEdgesRaw) ?? []).map { $0 / 100.0 },
            bpmLowerBounds: HRZoneEdges.decodeValues(zoneBpmEdgesRaw) ?? [])
    }

    var hasCustomHRZones: Bool { hrZoneConfig.isCustom(maxHR: Double(hrMax)) }

    var hrZoneSet: HRZoneSet {
        if let personal = personalZoneSet { return personal }
        return HRZones.zones(config: hrZoneConfig, maxHR: Double(hrMax),
                             autoSource: hrMaxOverride > 0 ? "manual" : resolvedMaxHR.source.rawValue)
    }

    var personalZoneSet: HRZoneSet? {
        guard hrZoneConfig.mode == .auto, zonesFromResting, zoneRestingFloor > 0,
              let bounds = ReserveZones.lowerBounds(resting: zoneRestingFloor, maxHR: Double(hrMax))
        else { return nil }
        let set = HRZones.zones(config: HRZoneConfig(mode: .bpm, percentLowerBounds: [], bpmLowerBounds: bounds),
                                maxHR: Double(hrMax), autoSource: "reserve")
        return HRZoneSet(zones: set.zones, maxHR: set.maxHR, source: "reserve")
    }

    func acceptMeasuredMax(_ bpm: Int, day: String) {
        hrMaxOverride = bpm
        hrMaxSource = "measured"
        hrMaxMeasuredDay = day
    }

    func setManualMax(_ bpm: Int) {
        hrMaxOverride = bpm
        hrMaxSource = ""
        hrMaxMeasuredDay = ""
    }

    var hrZoneThresholds: [Int] {
        get {
            let config = hrZoneConfig
            guard config.mode == .bpm,
                  HRZones.validatedBpmEdges(lowerBpm: config.bpmLowerBounds,
                                            maxHR: Double(hrMax)) != nil else { return [] }
            return config.bpmLowerBounds.map { Int($0.rounded()) }
        }
        set {
            if newValue.isEmpty {
                setHRZoneConfig(.auto)
            } else {
                setHRZoneConfig(HRZoneConfig(mode: .bpm,
                                             percentLowerBounds: hrZoneConfig.percentLowerBounds,
                                             bpmLowerBounds: newValue.map(Double.init)))
            }
        }
    }

    func stepHRZoneThreshold(at index: Int, up: Bool) {
        var next = hrZoneThresholds
        guard next.indices.contains(index) else { return }
        let gap = Int(HRZones.minBpmGap.rounded(.up))
        let low = index == 0
            ? Int(HRZones.minBpmEdge.rounded(.up))
            : next[index - 1] + gap
        let high = index == next.count - 1
            ? hrMax - gap
            : next[index + 1] - gap
        guard low <= high else { return }
        next[index] = min(max(next[index] + (up ? 1 : -1), low), high)
        hrZoneThresholds = next
    }

    func setCustomHRZonesEnabled(_ enabled: Bool) {
        hrZoneThresholds = enabled
            ? HRZones.defaultBpmLowerBounds(maxHR: Double(hrMax)).map { Int($0.rounded()) }
            : []
    }

    @discardableResult
    func setHRZoneConfig(_ config: HRZoneConfig) -> Bool {
        switch config.mode {
        case .auto:
            zoneModeRaw = HRZoneConfig.Mode.auto.rawValue
            return true
        case .percent:
            guard HRZones.validatedEdges(lowerPercents: config.percentLowerBounds) != nil else { return false }
            zonePercentEdgesRaw = HRZoneEdges.encodeValues(config.percentLowerBounds.map { $0 * 100.0 })
            zoneModeRaw = HRZoneConfig.Mode.percent.rawValue
            return true
        case .bpm:
            guard HRZones.validatedBpmEdges(lowerBpm: config.bpmLowerBounds,
                                            maxHR: Double(hrMax)) != nil else { return false }
            zoneBpmEdgesRaw = HRZoneEdges.encodeValues(config.bpmLowerBounds)
            zoneModeRaw = HRZoneConfig.Mode.bpm.rawValue
            return true
        }
    }

    func resetHRZones() { zoneModeRaw = HRZoneConfig.Mode.auto.rawValue }

    var cycleAwarenessApplies: Bool { Self.cycleAwarenessApplies(sex: sex) }

    nonisolated static func cycleAwarenessApplies(sex: String) -> Bool {
        sex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "male"
    }

    nonisolated static func cycleAwarenessVisible(sex: String, hidden: Bool) -> Bool {
        cycleAwarenessApplies(sex: sex) && !hidden
    }

    static let stepScaleRange: ClosedRange<Double> = 0.5...30.0

    static func stepScaleIncrement(for value: Double) -> Double {
        switch value {
        case ..<2.0: return 0.1
        case ..<5.0: return 0.5
        default: return 1.0
        }
    }

    static func steppedStepScale(_ value: Double, up: Bool) -> Double {
        let delta = up ? stepScaleIncrement(for: value)
                       : stepScaleIncrement(for: value - 0.0001)
        let next = ((value + (up ? delta : -delta)) / delta).rounded() * delta
        return min(max(next, stepScaleRange.lowerBound), stepScaleRange.upperBound)
    }
}
