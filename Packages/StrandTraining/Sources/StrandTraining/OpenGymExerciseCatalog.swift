import Foundation

public enum OpenGymExerciseCatalog {
    public static let archive: ExerciseCatalogArchive = {
        guard let url = Bundle.module.url(forResource: "opengym-catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? ExerciseCatalogArchive.decode(data)
        else {
            return ExerciseCatalogArchive(
                provider: "opengym",
                rights: ExerciseContentRights(provider: "", licence: "", allowsOfflineCache: false,
                                              allowsRedistribution: false),
                exercises: [])
        }
        return decoded
    }()

    public static var exercises: [TrainingExercise] { archive.exercises }
    public static var sourceRevision: String? { archive.sourceRevision }
}
