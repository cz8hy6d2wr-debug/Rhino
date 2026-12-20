import Foundation
import WhoopStore

enum WorkoutCatalog {

    struct Sport: Identifiable, Hashable {
        let name: String

        let isDistanceSport: Bool
        var id: String { name }
    }

    static let all: [Sport] = [
        Sport(name: "Running", isDistanceSport: true),
        Sport(name: "Walking", isDistanceSport: true),
        Sport(name: "Hiking", isDistanceSport: true),
        Sport(name: "Cycling", isDistanceSport: true),
        Sport(name: "Open-water swim", isDistanceSport: true),
        Sport(name: "Rowing", isDistanceSport: true),
        Sport(name: "Treadmill run", isDistanceSport: false),

        Sport(name: "Treadmill walk", isDistanceSport: false),
        Sport(name: "Indoor cycle", isDistanceSport: false),
        Sport(name: "Pool swim", isDistanceSport: false),
        Sport(name: "Row machine", isDistanceSport: false),
        Sport(name: "Elliptical", isDistanceSport: false),
        Sport(name: "Strength", isDistanceSport: false),

        Sport(name: "Bodybuilding", isDistanceSport: false),
        Sport(name: "Weightlifting", isDistanceSport: false),
        Sport(name: "HIIT", isDistanceSport: false),
        Sport(name: "Yoga", isDistanceSport: false),
        Sport(name: "Pilates", isDistanceSport: false),
        Sport(name: "Boxing", isDistanceSport: false),
        Sport(name: "Basketball", isDistanceSport: false),
        Sport(name: "Soccer", isDistanceSport: false),
        Sport(name: "Baseball", isDistanceSport: false),
        Sport(name: "Badminton", isDistanceSport: false),
        Sport(name: "Tennis", isDistanceSport: false),
        Sport(name: "Squash", isDistanceSport: false),
        Sport(name: "Racquetball", isDistanceSport: false),
        Sport(name: "Table tennis", isDistanceSport: false),
        Sport(name: "Volleyball", isDistanceSport: false),

        Sport(name: "Martial arts", isDistanceSport: false),
        Sport(name: "Dancing", isDistanceSport: false),
        Sport(name: "Golf", isDistanceSport: false),

        Sport(name: "Bouldering", isDistanceSport: false),
        Sport(name: "Outdoor climbing", isDistanceSport: true),
        Sport(name: "Climbing", isDistanceSport: false),
        Sport(name: "Stretching", isDistanceSport: false),

        Sport(name: "Skiing", isDistanceSport: true),
        Sport(name: "Snowboarding", isDistanceSport: true),

        Sport(name: "Padel", isDistanceSport: false),
        Sport(name: "Pickleball", isDistanceSport: false),

        Sport(name: "Bowling", isDistanceSport: false),

        Sport(name: "Ice Hockey", isDistanceSport: false),
        Sport(name: "American football", isDistanceSport: false),
        Sport(name: "Australian football", isDistanceSport: false),
        Sport(name: "Rugby", isDistanceSport: false),
        Sport(name: "Cricket", isDistanceSport: false),
        Sport(name: "Softball", isDistanceSport: false),
        Sport(name: "Handball", isDistanceSport: false),
        Sport(name: "Water polo", isDistanceSport: false),
        Sport(name: "Frisbee", isDistanceSport: false),
        Sport(name: "Surfing", isDistanceSport: false),
        Sport(name: "Kayaking", isDistanceSport: true),
        Sport(name: "Sailing", isDistanceSport: true),
        Sport(name: "Scuba diving", isDistanceSport: false),
        Sport(name: "Ice skating", isDistanceSport: false),
        Sport(name: "Inline skating", isDistanceSport: true),
        Sport(name: "Snowshoeing", isDistanceSport: true),
        Sport(name: "Gymnastics", isDistanceSport: false),
        Sport(name: "Fencing", isDistanceSport: false),
        Sport(name: "Calisthenics", isDistanceSport: false),
        Sport(name: "Stair climber", isDistanceSport: false),
        Sport(name: "Boot camp", isDistanceSport: false),
        Sport(name: "Lacrosse", isDistanceSport: false),
        Sport(name: "Field hockey", isDistanceSport: false),
        Sport(name: "CrossFit", isDistanceSport: false),
        Sport(name: "Kickboxing", isDistanceSport: false),
        Sport(name: "Mountain biking", isDistanceSport: false),
        Sport(name: "Skateboarding", isDistanceSport: false),
        Sport(name: "Stand-up paddleboard", isDistanceSport: false),
        Sport(name: "Spinning", isDistanceSport: false),
        Sport(name: "Jump rope", isDistanceSport: false),
        Sport(name: "Powerlifting", isDistanceSport: false),

        Sport(name: "Sexual activity", isDistanceSport: false),

        Sport(name: "Rucking", isDistanceSport: false),
        Sport(name: "Sand volleyball", isDistanceSport: false),
        Sport(name: "Archery", isDistanceSport: false),
        Sport(name: "Fishing", isDistanceSport: false),
        Sport(name: "Hunting", isDistanceSport: false),
        Sport(name: "Curling", isDistanceSport: false),
        Sport(name: "Netball", isDistanceSport: false),
        Sport(name: "Gaelic football", isDistanceSport: false),
        Sport(name: "Spikeball", isDistanceSport: false),

        Sport(name: "Meditation", isDistanceSport: false),
        Sport(name: "Horseback riding", isDistanceSport: false),
        Sport(name: "Wheelchair", isDistanceSport: false),
        Sport(name: "Gaming", isDistanceSport: false),
        Sport(name: "Motor racing", isDistanceSport: false),

        Sport(name: "Nordic walking", isDistanceSport: false),

        Sport(name: "Ballet", isDistanceSport: false),
        Sport(name: "Billiards", isDistanceSport: false),
        Sport(name: "Breakdancing", isDistanceSport: false),
        Sport(name: "Cheerleading", isDistanceSport: false),
        Sport(name: "Darts", isDistanceSport: false),
        Sport(name: "Disc golf", isDistanceSport: false),
        Sport(name: "Hurling/Camogie", isDistanceSport: false),
        Sport(name: "Jiu jitsu", isDistanceSport: false),
        Sport(name: "Judo", isDistanceSport: false),
        Sport(name: "Kiteboarding", isDistanceSport: false),
        Sport(name: "Motocross", isDistanceSport: false),
        Sport(name: "Muay Thai", isDistanceSport: false),
        Sport(name: "Paintball", isDistanceSport: false),
        Sport(name: "Parkour", isDistanceSport: false),
        Sport(name: "Polo", isDistanceSport: false),
        Sport(name: "Skydiving", isDistanceSport: false),
        Sport(name: "Other", isDistanceSport: false),
    ]

    static let defaultSportName = "Other"

    static func sport(named name: String) -> Sport? {
        let q = name.trimmingCharacters(in: .whitespaces)
        return all.first { $0.name.caseInsensitiveCompare(q) == .orderedSame }
    }

    static func matching(_ query: String) -> [Sport] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        return all.filter { $0.name.range(of: q, options: .caseInsensitive) != nil }
    }

    static let onFootSportNames: Set<String> = [
        "Running", "Walking", "Hiking", "Treadmill run", "Treadmill walk",
    ]

    static func isOnFoot(_ sportName: String) -> Bool {
        let q = sportName.trimmingCharacters(in: .whitespaces)
        return onFootSportNames.contains { $0.caseInsensitiveCompare(q) == .orderedSame }
    }

    static let noFootfallSportNames: Set<String> = [
        "Pool swim", "Open-water swim", "Cycling", "Indoor cycle", "Mountain biking", "Spinning",
        "Rowing", "Row machine", "Kayaking", "Stand-up paddleboard", "Surfing", "Sailing", "Wheelchair",
        "Swimming", "Paddling", "Hand cycling", "Wheelchair walk", "Wheelchair run", "Underwater diving",
        "Scuba diving", "Diving", "Biking", "Indoor Bike", "Rower", "Spin", "Assault bike", "Paddleboarding",
        "Canoeing",
    ]

    static func isNoFootfall(_ sportName: String) -> Bool {
        let q = sportName.trimmingCharacters(in: .whitespaces)
        return noFootfallSportNames.contains { $0.caseInsensitiveCompare(q) == .orderedSame }
    }

    static func stepExclusionSpans(_ rows: [WorkoutRow]) -> [Range<Int>] {
        rows.filter { $0.endTs > $0.startTs && isNoFootfall($0.sport) }.map { $0.startTs ..< $0.endTs }
    }
}
