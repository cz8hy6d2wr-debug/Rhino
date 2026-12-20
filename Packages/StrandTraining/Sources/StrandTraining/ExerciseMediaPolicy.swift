import Foundation

public enum ExerciseMediaPolicy {

    public static func bundledId(for exercise: TrainingExercise) -> String? {
        switch exercise.source {
        case .openGym, .exerciseDB: return exercise.sourceId
        case .noop where exercise.id.hasPrefix("aura:"):
            return exercise.sourceId.flatMap { AuraExerciseCatalog.mediaNumbers[$0] }
        default:
            let key = exercise.id.replacingOccurrences(of: "noop:", with: "")
            guard let media = TrainingStarterCatalog.mediaReferences[key] ?? exercise.mediaId else { return nil }
            return BundledExerciseCatalog.exercises.first { $0.mediaId == media }?.sourceId
        }
    }

    public static func hqClipName(for exercise: TrainingExercise) -> String? {
        HQClips.table.byExercise[exercise.id] ?? bundledId(for: exercise).flatMap { HQClips.table.byNumber[$0] }
    }

    public static func hqClipNames(for exercise: TrainingExercise) -> [String] {
        guard let main = hqClipName(for: exercise) else { return [] }
        return [main] + (HQClips.table.alternates?[exercise.id] ?? []).filter { $0 != main }
    }

    static var hqMappedExerciseIds: Set<String> {
        Set(HQClips.table.byExercise.keys).union((HQClips.table.alternates ?? [:]).keys)
    }

    private struct HQClips: Decodable {
        let byNumber: [String: String]
        let byExercise: [String: String]
        let alternates: [String: [String]]?

        static let table: HQClips = {
            guard let url = Bundle.module.url(forResource: "exercise-hq-clips", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let table = try? JSONDecoder().decode(HQClips.self, from: data) else {
                return HQClips(byNumber: [:], byExercise: [:], alternates: nil)
            }
            return table
        }()
    }
}
