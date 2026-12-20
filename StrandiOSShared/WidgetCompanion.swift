import Foundation

public struct WidgetCompanion: Codable, Equatable {
    public var streaksOn: Bool
    public var streakDays: Int
    public var legStart: Int?
    public var legTarget: Int?

    public var trainedOn: Date?
    public var restOn: Date?
    public var milestoneOn: Date?
    public var ownsFire: Bool
    public var ownsRoad: Bool

    public var biscuitOn: Bool?

    public init(streaksOn: Bool, streakDays: Int, legStart: Int?, legTarget: Int?, trainedOn: Date?, restOn: Date?,
                milestoneOn: Date?, ownsFire: Bool, ownsRoad: Bool, biscuitOn: Bool? = nil) {
        self.streaksOn = streaksOn; self.streakDays = streakDays; self.legStart = legStart; self.legTarget = legTarget
        self.trainedOn = trainedOn; self.restOn = restOn; self.milestoneOn = milestoneOn
        self.ownsFire = ownsFire; self.ownsRoad = ownsRoad; self.biscuitOn = biscuitOn
    }

    public func mood(at date: Date, calendar cal: Calendar = .current) -> String {
        let hour = cal.component(.hour, from: date)
        if hour >= 23 || hour < 6 { return "asleep" }
        func today(_ d: Date?) -> Bool { d.map { cal.isDate($0, inSameDayAs: date) } ?? false }
        if today(milestoneOn) { return "radiant" }
        if today(trainedOn) { return "proud" }
        if today(restOn) { return "calm" }
        if streaksOn, streakDays > 0, hour >= 16 { return "worried" }
        return "happy"
    }

    public static let moods = ["asleep", "radiant", "proud", "calm", "worried", "happy"]

    public static let storageKey = "noop.widget.companion.v1"
    public static let kinds = ["MoodWidget", "KeepersFireWidget", "ChestRoadWidget"]

    public static func load() -> WidgetCompanion? {
        guard let data = UserDefaults(suiteName: WidgetSnapshot.suiteName)?.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetCompanion.self, from: data)
    }

    @discardableResult
    public func saveIfChanged() -> Bool {
        guard self != Self.load(), let data = try? JSONEncoder().encode(self) else { return false }
        UserDefaults(suiteName: WidgetSnapshot.suiteName)?.set(data, forKey: Self.storageKey)
        return true
    }

    public static func pictureURL(_ name: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.suiteName)?
            .appendingPathComponent("companion-\(name).png")
    }
}
