import Foundation

public enum HistoricalLayoutSupport: Equatable, Sendable {

    case supported

    case decodesWithoutNamedSignal

    case unmapped
}

public func historicalLayoutSupport(version: Int,
                                    family: DeviceFamily,
                                    hasHeartRate: Bool,
                                    hasGravity: Bool,
                                    hasPpgWaveform: Bool) -> HistoricalLayoutSupport {
    let carriesNamedSignal = hasHeartRate || hasGravity || hasPpgWaveform
    switch family {
    case .whoop5:
        if !mappedWhoop5HistoricalVersions.contains(version) { return .unmapped }
        return carriesNamedSignal ? .supported : .decodesWithoutNamedSignal
    case .whoop4:
        return carriesNamedSignal ? .supported : .unmapped
    }
}
