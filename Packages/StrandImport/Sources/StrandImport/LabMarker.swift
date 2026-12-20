import Foundation

public enum LabMarkerCategory: String, Sendable, Codable, Equatable, CaseIterable {
    case bloodPanel
    case bloodPressure
    case bodyMeasurement
    case imaging
    case appointmentNote
    case other
}

public struct LabMarker: Sendable, Equatable, Codable {

    public var markerKey: String

    public var category: LabMarkerCategory

    public var value: Double?

    public var valueText: String?

    public var unit: String

    public var takenAt: Date

    public var source: String

    public var note: String?

    public var referenceText: String?

    public init(
        markerKey: String,
        category: LabMarkerCategory,
        value: Double?,
        valueText: String?,
        unit: String,
        takenAt: Date,
        source: String,
        note: String?,
        referenceText: String?
    ) {
        self.markerKey = markerKey
        self.category = category
        self.value = value
        self.valueText = valueText
        self.unit = unit
        self.takenAt = takenAt
        self.source = source
        self.note = note
        self.referenceText = referenceText
    }
}
