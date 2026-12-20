import Foundation
import StrandAnalytics

struct MetricDescriptor: Identifiable, Hashable {
    let key: String
    let title: String
    let category: String
    let unit: String
    let source: String
    let icon: String
    let decimals: Int
    let higherIsBetter: Bool?

    var description: String? = nil
    var id: String { source + ":" + key }

    var sourceLabel: String {
        switch source {
        case "apple-health": return "Apple Health"
        case "xiaomi-band":  return "Mi Band"
        case "smart-scale":  return String(localized: "Smart scale")
        case "nutrition-csv": return String(localized: "Nutrition")
        case "noop-mood":    return String(localized: "Mood")
        default:             return "Whoop"
        }
    }

    private var isEffort: Bool { key == "strain" }

    private var isSkinTemp: Bool { key == "skin_temp" }

    func format(_ v: Double) -> String {
        let n = decimals == 0 ? String(Int(v.rounded())) : String(format: "%.\(decimals)f", v)
        return unit.isEmpty ? n : "\(n) \(unit)"
    }

    func format(_ v: Double, effortScale: EffortScale) -> String {
        guard isEffort else { return format(v) }
        let n = UnitFormatter.effortDisplay(v, scale: effortScale)
        return "\(n) \(displayUnit(effortScale: effortScale))"
    }

    func format(_ v: Double, system: UnitSystem, temperature: TemperatureUnit,
                effortScale: EffortScale = .hundred) -> String {
        switch unit {
        case "kg":  return UnitFormatter.massFromKilograms(v, system: system)
        case "°C":

            if isSkinTemp {
                return SkinTempDisplay.format(v, fahrenheit: temperature == .fahrenheit, decimals: decimals)
            }
            return UnitFormatter.temperatureFromCelsius(v, unit: temperature, decimals: decimals)
        default:    return isEffort ? format(v, effortScale: effortScale) : format(v)
        }
    }

    func formatDelta(_ v: Double, system: UnitSystem, temperature: TemperatureUnit,
                     effortScale: EffortScale = .hundred) -> String {
        switch unit {
        case "kg":  return UnitFormatter.massFromKilograms(v, system: system)
        case "°C":  return UnitFormatter.temperatureDeltaFromCelsius(v, unit: temperature, decimals: decimals)
        default:
            guard isEffort else { return format(v) }

            let n = UnitFormatter.effortDisplay(v, scale: effortScale)
            return "\(n) \(displayUnit(effortScale: effortScale))"
        }
    }

    func displayUnit(system: UnitSystem, temperature: TemperatureUnit,
                     effortScale: EffortScale = .hundred) -> String {
        switch unit {
        case "kg":  return UnitFormatter.massUnit(system)
        case "°C":  return UnitFormatter.temperatureUnit(temperature)
        default:    return isEffort ? displayUnit(effortScale: effortScale) : unit
        }
    }

    func displayUnit(effortScale: EffortScale) -> String {
        guard isEffort else { return unit }
        return "/" + UnitFormatter.effortScaleMax(effortScale)
    }
}

enum MetricCatalog {
    static let categories = ["Heart", "Charge", "Rest", "Effort", "Health", "Nutrition", "Mind"]

    static let all: [MetricDescriptor] = [

        d("avg_hr", String(localized: "Average Heart Rate"), "Heart", "bpm", "my-whoop", "heart", 0, nil),
        d("max_hr", String(localized: "Max Heart Rate"), "Heart", "bpm", "my-whoop", "bolt.heart", 0, nil),
        d("energy_kcal", String(localized: "Calories"), "Heart", "kcal", "my-whoop", "flame", 0, nil),
        d("vo2max", String(localized: "VO₂ Max"), "Heart", "", "apple-health", "lungs.fill", 1, true,
          String(localized: "The most oxygen your body can use, in millilitres per kilo per minute. It is one of the strongest single markers of long-term health, and it rises with steady and hard cardio. Aura reads it from Apple Health; a watch estimates it from outdoor walks and runs with heart rate.")),
        d("fitness_age", String(localized: "Fitness Age"), "Heart", "yrs", "my-whoop", "figure.run", 0, false),
        d("vo2max_est", String(localized: "VO₂ Max (estimated)"), "Heart", "", "my-whoop", "lungs", 1, true),
        d("vitality", String(localized: "Vitality"), "Heart", "", "my-whoop", "sparkles", 0, true),
        d("body_age", String(localized: "Body Age"), "Heart", "yrs", "my-whoop", "figure.stand", 0, false),

        d("recovery", String(localized: "Recovery"), "Charge", "%", "my-whoop", "heart.circle", 0, true,
          String(localized: "How recovered you are, led by HRV versus your personal baseline.")),
        d("hrv", String(localized: "HRV"), "Charge", "ms", "my-whoop", "waveform.path.ecg", 0, true),
        d("rhr", String(localized: "Resting Heart Rate"), "Charge", "bpm", "my-whoop", "heart", 0, false),
        d("resp_rate", String(localized: "Respiratory Rate"), "Charge", "rpm", "my-whoop", "lungs", 1, nil),
        d("spo2", String(localized: "Blood Oxygen"), "Charge", "%", "my-whoop", "drop", 0, true),
        d("skin_temp", String(localized: "Skin Temperature"), "Charge", "°C", "my-whoop", "thermometer", 1, nil),

        d("sleep_performance", String(localized: "Sleep Score"), "Rest", "%", "my-whoop", "moon.stars", 0, true,
          String(localized: "How restorative your sleep was: duration, efficiency, deep+REM, timing.")),
        d("in_bed_min", String(localized: "Time in Bed"), "Rest", "min", "my-whoop", "bed.double", 0, nil),
        d("sleep_total_min", String(localized: "Time Asleep"), "Rest", "min", "my-whoop", "moon.zzz", 0, true),
        d("hours_vs_needed_pct", String(localized: "Hours vs Needed"), "Rest", "%", "my-whoop", "gauge.medium", 0, true),
        d("sleep_consistency", String(localized: "Sleep Consistency"), "Rest", "%", "my-whoop", "calendar", 0, true),
        d("restorative_pct", String(localized: "Restorative Sleep"), "Rest", "%", "my-whoop", "sparkles", 0, true),
        d("restorative_min", String(localized: "Restorative Sleep"), "Rest", "min", "my-whoop", "sparkles", 0, true),
        d("sleep_efficiency", String(localized: "Sleep Efficiency"), "Rest", "%", "my-whoop", "bed.double.fill", 0, true),
        d("sleep_deep_min", String(localized: "Deep Sleep"), "Rest", "min", "my-whoop", "moon.fill", 0, true),
        d("sleep_rem_min", String(localized: "REM Sleep"), "Rest", "min", "my-whoop", "moon.haze", 0, true),
        d("sleep_light_min", String(localized: "Light Sleep"), "Rest", "min", "my-whoop", "moon", 0, nil),
        d("sleep_need_min", String(localized: "Sleep Need"), "Rest", "min", "my-whoop", "gauge", 0, nil),
        d("sleep_debt_min", String(localized: "Sleep Debt"), "Rest", "min", "my-whoop", "exclamationmark.circle", 0, false),

        d("strain", String(localized: "Strain"), "Effort", "/100", "my-whoop", "flame", 1, nil,
          String(localized: "Cardiovascular load for the day, on a 0-100 scale (was 0-21).")),
        d("steps", String(localized: "Steps"), "Effort", "", "apple-health", "figure.walk", 0, true),

        d("steps", String(localized: "Steps"), "Effort", "steps", "my-whoop", "figure.walk", 0, true),

        d("steps_est", String(localized: "Steps (estimated)"), "Effort", "steps", "my-whoop", "figure.walk.motion", 0, true,
          String(localized: "Estimated from your WHOOP's motion, calibrated to your phone. Not a measured step count.")),
        d("hr_zones13_min", String(localized: "HR Zones 1–3"), "Effort", "min", "my-whoop", "heart", 0, nil),
        d("hr_zones45_min", String(localized: "HR Zones 4–5"), "Effort", "min", "my-whoop", "heart.fill", 0, nil),
        d("hr_zones_all_min", String(localized: "HR Zones (All)"), "Effort", "min", "my-whoop", "heart.text.square", 0, nil),
        d("strength_min", String(localized: "Strength Activity Time"), "Effort", "min", "my-whoop", "dumbbell", 0, nil),
        d("active_kcal", String(localized: "Active Energy"), "Effort", "kcal", "apple-health", "flame.fill", 0, nil),

        d("weight", String(localized: "Weight"), "Health", "kg", "apple-health", "scalemass", 1, nil),
        d("body_fat", String(localized: "Body Fat"), "Health", "%", "apple-health", "percent", 1, false),
        d("lean_mass", String(localized: "Lean Body Mass"), "Health", "kg", "apple-health", "figure.arms.open", 1, true),
        d("bmi", "BMI", "Health", "", "apple-health", "figure", 1, nil),
        d("stress", String(localized: "Day Stress"), "Health", "/3", "my-whoop", "gauge.with.dots.needle.50percent", 1, false),

        d("scale_weight", String(localized: "Weight (scale)"), "Body composition", "kg", "smart-scale", "scalemass", 1, nil,
          String(localized: "Your weight, measured by the scale.")),
        d("scale_bmi", "BMI (scale)", "Body composition", "", "smart-scale", "figure", 1, nil,
          String(localized: "Weight against height. It can't tell muscle from fat.")),
        d("scale_body_fat", String(localized: "Body fat (scale)"), "Body composition", "%", "smart-scale", "percent", 1, false,
          String(localized: "The share of your weight that is fat. Worked out from the scale's readings, not measured directly.")),
        d("scale_fat_mass", String(localized: "Fat mass"), "Body composition", "kg", "smart-scale", "drop.circle", 1, false,
          String(localized: "How much of your weight is fat. Worked out from the scale's readings, not measured directly.")),
        d("scale_fat_free", String(localized: "Fat-free mass"), "Body composition", "kg", "smart-scale", "figure.arms.open", 1, true,
          String(localized: "Everything that isn't fat: muscle, water, bone and organs. Worked out from the scale's readings, not measured directly.")),
        d("scale_muscle", String(localized: "Muscle mass"), "Body composition", "kg", "smart-scale", "figure.strengthtraining.traditional", 1, true,
          String(localized: "Soft lean mass, which includes smooth muscle and water held in muscle. Worked out from the scale's readings, not measured directly.")),
        d("scale_skeletal", String(localized: "Skeletal muscle"), "Body composition", "kg", "smart-scale", "dumbbell", 1, true,
          String(localized: "The muscle you train. Worked out from the scale's readings, not measured directly.")),
        d("scale_water", String(localized: "Body water"), "Body composition", "kg", "smart-scale", "drop.fill", 1, nil,
          String(localized: "How much of your weight is water. It moves day to day with food, drink and exercise. Worked out from the scale's readings, not measured directly.")),
        d("scale_water_pct", String(localized: "Body water %"), "Body composition", "%", "smart-scale", "drop", 1, nil,
          String(localized: "The share of your weight that is water. Worked out from the scale's readings, not measured directly.")),
        d("scale_protein", String(localized: "Protein mass"), "Body composition", "kg", "smart-scale", "p.circle.fill", 1, true,
          String(localized: "How much of your weight is protein. Worked out from the scale's readings, not measured directly.")),
        d("scale_protein_pct", String(localized: "Protein %"), "Body composition", "%", "smart-scale", "p.circle", 1, true,
          String(localized: "The share of your weight that is protein. Worked out from the scale's readings, not measured directly.")),
        d("scale_bone", String(localized: "Bone mass"), "Body composition", "kg", "smart-scale", "figure.stand", 1, nil,
          String(localized: "An estimate from your size. A scale can't measure bone.")),
        d("scale_visceral", String(localized: "Visceral fat"), "Body composition", "", "smart-scale", "circle.dotted", 1, false,
          String(localized: "A level for fat around the organs. A scale estimates this loosely, so read the trend, not the number.")),
        d("scale_metabolism", String(localized: "Metabolism"), "Body composition", "kcal", "smart-scale", "flame", 0, nil,
          String(localized: "Energy your body uses at rest in a day. Worked out from the scale's readings, not measured directly.")),
        d("scale_body_age", String(localized: "Scale body age"), "Body composition", "years", "smart-scale", "calendar", 0, false,
          String(localized: "The scale's own age estimate. Noop's Body Age is separate and uses far more.")),
        d("scale_score", String(localized: "Scale score"), "Body composition", "", "smart-scale", "star", 0, true,
          String(localized: "The scale's overall score out of 100.")),
        d("scale_waist_hip", String(localized: "Waist-to-hip ratio"), "Body composition", "", "smart-scale", "ruler", 2, false,
          String(localized: "Estimated by the scale, not measured with a tape.")),
        d("scale_standard_weight", String(localized: "Standard weight"), "Body composition", "kg", "smart-scale", "target", 1, nil,
          String(localized: "A reference weight for your height, not a goal.")),
        d("scale_heart_rate", String(localized: "Heart rate (scale)"), "Body composition", "bpm", "smart-scale", "heart", 0, nil,
          String(localized: "Your pulse while standing on the scale, so not a resting heart rate.")),

        d("calories_in", String(localized: "Calories In"), "Nutrition", "kcal", "nutrition-csv", "fork.knife", 0, nil),
        d("protein_g", String(localized: "Protein"), "Nutrition", "g", "nutrition-csv", "p.circle", 0, nil),
        d("carbs_g", String(localized: "Carbs"), "Nutrition", "g", "nutrition-csv", "c.circle", 0, nil),
        d("fat_g", String(localized: "Fat"), "Nutrition", "g", "nutrition-csv", "f.circle", 0, nil),

        d("mood", String(localized: "Mood"), "Mind", "/5", "noop-mood", "face.smiling", 0, true),

        d("avg_hr", String(localized: "Average Heart Rate"), "Heart", "bpm", "xiaomi-band", "heart", 0, nil),
        d("max_hr", String(localized: "Max Heart Rate"), "Heart", "bpm", "xiaomi-band", "bolt.heart", 0, nil),
        d("energy_kcal", String(localized: "Calories"), "Heart", "kcal", "xiaomi-band", "flame", 0, nil),
        d("vitality", String(localized: "Vitality"), "Heart", "", "xiaomi-band", "sparkles", 0, true),
        d("rhr", String(localized: "Resting Heart Rate"), "Charge", "bpm", "xiaomi-band", "heart", 0, false),
        d("spo2", String(localized: "Blood Oxygen"), "Charge", "%", "xiaomi-band", "drop", 0, true),
        d("sleep_total_min", String(localized: "Time Asleep"), "Rest", "min", "xiaomi-band", "moon.zzz", 0, true),
        d("sleep_deep_min", String(localized: "Deep Sleep"), "Rest", "min", "xiaomi-band", "moon.fill", 0, true),
        d("sleep_rem_min", String(localized: "REM Sleep"), "Rest", "min", "xiaomi-band", "moon.haze", 0, true),
        d("sleep_light_min", String(localized: "Light Sleep"), "Rest", "min", "xiaomi-band", "moon", 0, nil),
        d("sleep_score", String(localized: "Sleep Score"), "Rest", "", "xiaomi-band", "moon.stars", 0, true),
        d("steps", String(localized: "Steps"), "Effort", "", "xiaomi-band", "figure.walk", 0, true),
        d("intensity_min", String(localized: "Intensity Minutes"), "Effort", "min", "xiaomi-band", "figure.run", 0, true),
        d("stress", String(localized: "Stress"), "Health", "/100", "xiaomi-band", "gauge.with.dots.needle.50percent", 0, false),
    ]

    static func inCategory(_ c: String) -> [MetricDescriptor] { all.filter { $0.category == c } }

    static let combinedStepsSource = "noop-combined-steps"

    static func metric(key: String, source: String) -> MetricDescriptor? {
        if key == "steps", source == combinedStepsSource {
            return d("steps", String(localized: "Steps"), "Effort", "", source, "figure.walk", 0, true)
        }
        return all.first { $0.key == key && $0.source == source }
    }

    static func todayStepsMetric(hasMeasuredSteps: Bool, hasImportedSteps: Bool = false) -> MetricDescriptor? {
        if hasMeasuredSteps { return metric(key: "steps", source: "my-whoop") }
        if hasImportedSteps { return metric(key: "steps", source: "apple-health") }
        return metric(key: "steps_est", source: "my-whoop")
    }

    static func todayCaloriesMetric(hasImportedKcal: Bool, hasOnDeviceKcal: Bool = false) -> MetricDescriptor? {
        if hasImportedKcal { return metric(key: "active_kcal", source: "apple-health") }
        if hasOnDeviceKcal { return metric(key: "energy_kcal", source: "my-whoop") }
        return metric(key: "energy_kcal", source: "my-whoop")
    }

    static func categoryDisplayName(_ category: String) -> String {
        switch category {
        case "Heart":     return String(localized: "Heart")
        case "Charge":    return String(localized: "Recovery")
        case "Rest":      return String(localized: "Sleep")
        case "Effort":    return String(localized: "Strain")
        case "Health":    return String(localized: "Health")
        case "Nutrition": return String(localized: "Nutrition")
        case "Mind":      return String(localized: "Mind")
        default:          return category
        }
    }

    private static func d(_ key: String, _ title: String, _ category: String, _ unit: String,
                          _ source: String, _ icon: String, _ decimals: Int,
                          _ higherIsBetter: Bool?, _ description: String? = nil) -> MetricDescriptor {
        MetricDescriptor(key: key, title: title, category: category, unit: unit,
                         source: source, icon: icon, decimals: decimals, higherIsBetter: higherIsBetter,
                         description: description)
    }
}
