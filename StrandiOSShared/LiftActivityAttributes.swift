#if os(iOS)
import Foundation
import ActivityKit

public struct LiftActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {

        public var isResting: Bool

        public var isPaused: Bool

        public var isReady: Bool

        public var programName: String

        public var exercise: String

        public var status: String

        public var detail: String?

        public var progress: String
        public var setsDone: Int
        public var setsPlanned: Int
        public var bpm: Int?

        public var next: String

        public var stageStartedAt: Date

        public var restEndsAt: Date?

        public var heldClockSeconds: Int?

        public var trackExercise: String?

        public var trackSet: Int?
        public var trackSetCount: Int?
        public var trackSetsDone: Int?

        public var trackDetail: String?

        public var holdEndsAt: Date?

        public var sessionStartedAt: Date?

        public var heldSessionSeconds: Int?

        public var allDone: Bool?

        public init(isResting: Bool, isPaused: Bool = false, isReady: Bool = false,
                    programName: String = "", exercise: String, status: String, detail: String?,
                    progress: String = "",
                    setsDone: Int = 0, setsPlanned: Int = 0, bpm: Int? = nil, next: String = "",
                    stageStartedAt: Date, restEndsAt: Date?, heldClockSeconds: Int? = nil,
                    trackExercise: String? = nil, trackSet: Int? = nil, trackSetCount: Int? = nil,
                    trackSetsDone: Int? = nil, trackDetail: String? = nil, holdEndsAt: Date? = nil,
                    sessionStartedAt: Date? = nil, heldSessionSeconds: Int? = nil, allDone: Bool? = nil) {
            self.isResting = isResting
            self.isPaused = isPaused
            self.isReady = isReady
            self.programName = programName
            self.exercise = exercise
            self.status = status
            self.detail = detail
            self.progress = progress
            self.setsDone = setsDone
            self.setsPlanned = setsPlanned
            self.bpm = bpm
            self.next = next
            self.stageStartedAt = stageStartedAt
            self.restEndsAt = restEndsAt
            self.heldClockSeconds = heldClockSeconds
            self.trackExercise = trackExercise
            self.trackSet = trackSet
            self.trackSetCount = trackSetCount
            self.trackSetsDone = trackSetsDone
            self.trackDetail = trackDetail
            self.holdEndsAt = holdEndsAt
            self.sessionStartedAt = sessionStartedAt
            self.heldSessionSeconds = heldSessionSeconds
            self.allDone = allDone
        }
    }

    public init() {}
}
#endif
