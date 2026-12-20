#if os(iOS)
import Foundation
import ScaleProtocol
import WhoopStore

enum NoopScaleData {
    static let source = "smart-scale"

    static let pinnedKeys = ["scale_weight", "scale_body_fat", "scale_muscle", "scale_visceral", "scale_water_pct", "scale_metabolism"]
    static let autoPinnedKey = "noop.scale.autoPinned"

    @MainActor
    static func pinNewMarkers(_ points: [MetricPoint], defaults: UserDefaults = .standard) {
        let done = (defaults.string(forKey: autoPinnedKey) ?? "").split(separator: ",").map(String.init)
        let keys = Set(points.map(\.key))
        let fresh = pinnedKeys.filter { keys.contains($0) }.map { source + ":" + $0 }.filter { !done.contains($0) }
        guard !fresh.isEmpty else { return }

        let pins = fresh.map { NoopBodySeries.canonical[$0] ?? $0 }
        let raw = defaults.string(forKey: NoopMarkers.storageKey) ?? ""

        let pinned = NoopMarkers.decode(raw).filter { NoopMarkers.descriptor($0) != nil }
        defaults.set(NoopMarkers.encode(pinned + pins.filter { !pinned.contains($0) }), forKey: NoopMarkers.storageKey)
        defaults.set((done + fresh).joined(separator: ","), forKey: autoPinnedKey)
    }

    struct Person {
        let age: Int
        let male: Bool
        let heightCm: Double
    }

    static func composition(_ reading: XiaomiS400Session.Reading, person: Person, formula: String) -> S400Composition? {
        guard let low = reading.lowOhm else { return nil }
        let inputs = S400Inputs(age: person.age, male: person.male, heightCm: person.heightCm,
                                weightKg: reading.weightKg, lowOhm: low, highOhm: reading.highOhm)
        if formula == NoopScaleSettings.published { return S400PublishedFormulas.compute(inputs) }
        return S400XiaomiFit.compute(inputs) ?? S400PublishedFormulas.compute(inputs)
    }

    static func composition(_ m: ScaleMeasurement) -> S400Composition? {
        guard m.bodyFatPercent != nil else { return nil }
        var c = S400Composition.empty
        c.bodyFatPercent = m.bodyFatPercent
        c.fatMassKg = m.bodyFatPercent.map { m.weightKg * $0 / 100 }
        c.fatFreeMassKg = m.fatFreeMassKg ?? m.bodyFatPercent.map { m.weightKg * (1 - $0 / 100) }
        c.waterPercent = m.waterPercent
        c.waterKg = m.waterPercent.map { m.weightKg * $0 / 100 }
        c.softLeanMassKg = m.musclePercent.map { m.weightKg * $0 / 100 }
        c.boneKg = m.boneKg
        c.visceralFatLevel = m.visceralFat
        c.basalMetabolismKcal = m.basalMetabolismKcal
        return c
    }

    static func noteFields(_ m: ScaleMeasurement) -> [String: Any] {
        var fields: [String: Any] = [:]
        if let v = m.resistanceOhm { fields["lowOhm"] = v }
        if let v = m.heartRate { fields["heartRate"] = v }
        if let v = m.bodyFatPercent { fields["bodyFat"] = v }
        if let v = m.waterPercent { fields["water"] = v }
        if let v = m.musclePercent { fields["muscle"] = v }
        if let v = m.boneKg { fields["bone"] = v }
        if let v = m.basalMetabolismKcal { fields["metabolism"] = v }
        if let v = m.fatFreeMassKg { fields["fatFree"] = v }
        if let v = m.visceralFat { fields["visceral"] = v }
        return fields
    }

    private static func measurement(weightKg: Double, fields: [String: Any]) -> ScaleMeasurement {
        var m = ScaleMeasurement(weightKg: weightKg)
        m.resistanceOhm = fields["lowOhm"] as? Double
        m.heartRate = fields["heartRate"] as? Int
        m.bodyFatPercent = fields["bodyFat"] as? Double
        m.waterPercent = fields["water"] as? Double
        m.musclePercent = fields["muscle"] as? Double
        m.boneKg = fields["bone"] as? Double
        m.basalMetabolismKcal = fields["metabolism"] as? Double
        m.fatFreeMassKg = fields["fatFree"] as? Double
        m.visceralFat = fields["visceral"] as? Double
        return m
    }

    static func points(day: String, reading: XiaomiS400Session.Reading, person: Person, formula: String) -> [MetricPoint] {
        points(day: day, weightKg: reading.weightKg, heartRate: reading.heartRate, person: person,
               composition: composition(reading, person: person, formula: formula))
    }

    static func points(day: String, measurement m: ScaleMeasurement, person: Person) -> [MetricPoint] {
        points(day: day, weightKg: m.weightKg, heartRate: m.heartRate, person: person, composition: composition(m))
    }

    private static func points(day: String, weightKg: Double, heartRate: Int?, person: Person, composition: S400Composition?) -> [MetricPoint] {
        var out = [MetricPoint(day: day, key: "scale_weight", value: weightKg)]
        func add(_ key: String, _ value: Double?) {
            if let value { out.append(MetricPoint(day: day, key: key, value: value)) }
        }
        if person.heightCm > 0 { add("scale_bmi", weightKg / pow(person.heightCm / 100, 2)) }
        add("scale_heart_rate", heartRate.map(Double.init))
        guard let c = composition else { return out }
        add("scale_body_fat", c.bodyFatPercent)
        add("scale_fat_mass", c.fatMassKg)
        add("scale_fat_free", c.fatFreeMassKg)
        add("scale_water", c.waterKg)
        add("scale_water_pct", c.waterPercent)
        add("scale_skeletal", c.skeletalMuscleKg)
        add("scale_muscle", c.softLeanMassKg)
        add("scale_protein", c.proteinKg)
        add("scale_protein_pct", c.proteinPercent)
        add("scale_bone", c.boneKg)
        add("scale_visceral", c.visceralFatLevel)
        add("scale_metabolism", c.basalMetabolismKcal)
        add("scale_body_age", c.bodyAge)
        add("scale_score", c.score)
        add("scale_waist_hip", c.waistHipRatio)
        add("scale_standard_weight", c.standardWeightKg)
        return out
    }

    static func reading(fromWeightRow row: BodyMeasurementRow) -> XiaomiS400Session.Reading? {
        guard row.kind == .weight, let note = row.note,
              let fields = try? JSONSerialization.jsonObject(with: Data(note.utf8)) as? [String: Any],
              let source = fields["source"] as? String, source == NoopScaleSettings.s400 else { return nil }
        return .init(weightKg: row.value, lowOhm: fields["lowOhm"] as? Double, highOhm: fields["highOhm"] as? Double,
                     heartRate: fields["heartRate"] as? Int)
    }

    static func healthReading(_ row: BodyMeasurementRow, person: Person)
        -> (scale: NoopProfileWeight.HealthSample.Scale?, composition: S400Composition?)? {
        guard row.kind == .weight, let note = row.note,
              let fields = try? JSONSerialization.jsonObject(with: Data(note.utf8)) as? [String: Any],
              let source = fields["source"] as? String else { return nil }
        let composition: S400Composition?
        if let reading = reading(fromWeightRow: row) {
            composition = person.heightCm > 50 && person.age > 0
                ? Self.composition(reading, person: person, formula: fields["formula"] as? String ?? NoopScaleSettings.xiaomi)
                : nil
        } else {
            composition = Self.composition(measurement(weightKg: row.value, fields: fields))
        }
        var scale: NoopProfileWeight.HealthSample.Scale?
        if let entry = ScaleCatalog.entry(id: source) {
            scale = .init(manufacturer: entry.brand, model: entry.model)
        } else if source == NoopScaleSettings.s400 {
            scale = .init(manufacturer: "Xiaomi", model: "S400")
        }
        return (scale: scale, composition: composition)
    }

    static func rebuild(store: WhoopStore, deviceId: String, person: Person, formula: String) async {
        let rows = (try? await store.bodyMeasurements(deviceId: deviceId)) ?? []
        let points = rows.sorted { $0.ts < $1.ts }.flatMap { row -> [MetricPoint] in
            let day = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(row.ts)))
            if let reading = reading(fromWeightRow: row) {
                return Self.points(day: day, reading: reading, person: person, formula: formula)
            }
            guard row.kind == .weight, let note = row.note,
                  let fields = try? JSONSerialization.jsonObject(with: Data(note.utf8)) as? [String: Any],
                  fields["source"] != nil else { return [] }
            return Self.points(day: day, measurement: measurement(weightKg: row.value, fields: fields), person: person)
        }
        _ = try? await store.upsertMetricSeries(points, deviceId: source)
    }
}
#endif
