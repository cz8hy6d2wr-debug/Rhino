import Foundation

public enum ScaleGattCommand: Equatable, Sendable {
    case subscribe(service: String, characteristic: String)
    case write(service: String, characteristic: String, bytes: [UInt8], withResponse: Bool)
    case read(service: String, characteristic: String)
    case disconnect
}

public struct ScaleGattContext: Equatable, Sendable {
    public var user: ScaleUser
    public var now: Date

    public var characteristics: Set<String>

    public var saved: [String: String]

    public init(user: ScaleUser, now: Date = Date(), characteristics: Set<String> = [], saved: [String: String] = [:]) {
        self.user = user; self.now = now; self.characteristics = characteristics; self.saved = saved
    }
}

public struct ScaleGattOutput: Equatable, Sendable {
    public var commands: [ScaleGattCommand]

    public var measurements: [ScaleMeasurement]
    public var liveKg: Double?

    public var wakeAfter: TimeInterval?
    public var save: [String: String]

    public var finished: Bool

    public init(commands: [ScaleGattCommand] = [], measurements: [ScaleMeasurement] = [], liveKg: Double? = nil,
                wakeAfter: TimeInterval? = nil, save: [String: String] = [:], finished: Bool = false) {
        self.commands = commands; self.measurements = measurements; self.liveKg = liveKg
        self.wakeAfter = wakeAfter; self.save = save; self.finished = finished
    }
}

public protocol ScaleGattDriver: Sendable {

    var id: String { get }
    var displayName: String { get }
    func matches(_ ad: ScaleAdvertisement) -> Bool

    mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput

    mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput
    mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput

    mutating func prepare(advertisement ad: ScaleAdvertisement)

    mutating func disconnected(_ context: ScaleGattContext) -> ScaleGattOutput
}

public extension ScaleGattDriver {
    mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput { ScaleGattOutput() }
    mutating func prepare(advertisement ad: ScaleAdvertisement) {}
    mutating func disconnected(_ context: ScaleGattContext) -> ScaleGattOutput { ScaleGattOutput() }
}

public enum ScaleBytes {
    public static func u16le(_ b: [UInt8], _ i: Int) -> Int? {
        guard i >= 0, i + 1 < b.count else { return nil }
        return Int(b[i]) | Int(b[i + 1]) << 8
    }

    public static func u16be(_ b: [UInt8], _ i: Int) -> Int? {
        guard i >= 0, i + 1 < b.count else { return nil }
        return Int(b[i]) << 8 | Int(b[i + 1])
    }

    public static func u32le(_ b: [UInt8], _ i: Int) -> Int? {
        guard i >= 0, i + 3 < b.count else { return nil }
        return Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24
    }

    public static func u32be(_ b: [UInt8], _ i: Int) -> Int? {
        guard i >= 0, i + 3 < b.count else { return nil }
        return Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
    }

    public static func hex(_ text: String) -> [UInt8] {
        let digits = Array(text.filter { !$0.isWhitespace })
        return stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
    }
}
