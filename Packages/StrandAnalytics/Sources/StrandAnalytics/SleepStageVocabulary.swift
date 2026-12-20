public enum SleepStageVocabulary {

    public static func isWake(_ stage: String) -> Bool {
        let s = stage.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s == "wake" || s == "awake"
    }
}
