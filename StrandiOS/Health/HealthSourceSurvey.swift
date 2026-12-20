#if os(iOS)
import Foundation
import HealthKit

enum HealthSourceSurvey {
    static let launchArgument = "--noop-health-survey"
    static let fileName = "health-survey.json"

    private static let quantityTypes: [HKQuantityTypeIdentifier] = [
        .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .walkingHeartRateAverage,
        .oxygenSaturation, .respiratoryRate, .bodyTemperature, .appleSleepingWristTemperature,
        .stepCount, .distanceWalkingRunning, .activeEnergyBurned, .basalEnergyBurned, .vo2Max,
        .bodyMass, .bodyFatPercentage, .dietaryWater, .dietaryCaffeine, .dietaryEnergyConsumed,
    ]

    struct SourceReport: Encodable {
        var name: String
        var bundleId: String
        var count: Int
        var first: Date?
        var last: Date?

        var medianGapSeconds: Double?
        var devices: [String]
        var productTypes: [String]
        var metadataKeys: [String]
        var isAura: Bool
        var newest: [String]
    }

    struct TypeReport: Encodable {
        var type: String
        var authorizedToRead: String
        var sources: [SourceReport]
    }

    @MainActor
    static func runIfAsked(store: HKHealthStore) {
        guard CommandLine.arguments.contains(launchArgument) else { return }
        Task.detached { await run(store: store) }
    }

    static func run(store: HKHealthStore, days: Int = 14) async {
        let end = Date()
        let start = end.addingTimeInterval(-Double(days) * 86_400)
        var reports: [TypeReport] = []
        var types: [HKSampleType] = quantityTypes.compactMap { HKQuantityType.quantityType(forIdentifier: $0) }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.append(sleep) }
        types.append(HKObjectType.workoutType())
        for type in types {
            let samples = await fetch(type, start: start, end: end, store: store)
            let grouped = Dictionary(grouping: samples) { $0.sourceRevision.source.bundleIdentifier }
            let sources = grouped.values.map { report(for: $0, type: type) }.sorted { $0.count > $1.count }
            reports.append(TypeReport(type: type.identifier,
                                      authorizedToRead: samples.isEmpty ? "unknown or empty" : "yes",
                                      sources: sources))
        }
        let payload: [String: AnyEncodable] = [
            "generatedAt": AnyEncodable(end), "days": AnyEncodable(days), "types": AnyEncodable(reports),
        ]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload),
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? data.write(to: folder.appendingPathComponent(fileName), options: .atomic)
    }

    private static func fetch(_ type: HKSampleType, start: Date, end: Date, store: HKHealthStore) async -> [HKSample] {
        await withCheckedContinuation { cont in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            store.execute(HKSampleQuery(sampleType: type, predicate: predicate, limit: 200_000,
                                        sortDescriptors: [sort]) { _, samples, _ in
                cont.resume(returning: samples ?? [])
            })
        }
    }

    private static func report(for samples: [HKSample], type: HKSampleType) -> SourceReport {
        let source = samples[0].sourceRevision
        let starts = samples.map(\.startDate)
        let gaps = zip(starts.dropFirst(), starts).map { $0.timeIntervalSince($1) }.filter { $0 > 0 }.sorted()
        let devices = Set(samples.compactMap { s -> String? in
            guard let d = s.device else { return nil }
            return [d.name, d.manufacturer, d.model].compactMap { $0 }.joined(separator: " / ")
        })
        let products = Set(samples.compactMap { $0.sourceRevision.productType })
        let keys = Set(samples.flatMap { ($0.metadata ?? [:]).keys })
        let aura = samples.contains { HealthKitBridge.isNoopAuthored(
            currentSource: $0.sourceRevision.source == HKSource.default(),
            origin: $0.metadata?[HealthKitBridge.originMetadataKey] as? String,
            externalUUID: $0.metadata?[HKMetadataKeyExternalUUID] as? String) }
        return SourceReport(
            name: source.source.name, bundleId: source.source.bundleIdentifier, count: samples.count,
            first: starts.first, last: starts.last,
            medianGapSeconds: gaps.isEmpty ? nil : gaps[gaps.count / 2],
            devices: devices.sorted(), productTypes: products.sorted(), metadataKeys: keys.sorted(),
            isAura: aura, newest: samples.suffix(3).map { describe($0) })
    }

    private static func describe(_ sample: HKSample) -> String {
        let at = ISO8601DateFormatter().string(from: sample.startDate)
        let span = Int(sample.endDate.timeIntervalSince(sample.startDate))
        switch sample {
        case let q as HKQuantitySample: return "\(at) +\(span)s \(q.quantity)"
        case let c as HKCategorySample: return "\(at) +\(span)s value \(c.value)"
        case let w as HKWorkout: return "\(at) +\(span)s workout \(w.workoutActivityType.rawValue)"
        default: return "\(at) +\(span)s"
        }
    }
}

private struct AnyEncodable: Encodable {
    let encode: (Encoder) throws -> Void
    init<T: Encodable>(_ value: T) { encode = value.encode }
    func encode(to encoder: Encoder) throws { try encode(encoder) }
}
#endif
