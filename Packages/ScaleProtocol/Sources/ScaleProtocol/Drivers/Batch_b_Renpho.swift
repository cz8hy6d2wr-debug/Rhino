import Foundation

public struct RenphoESWBE28Driver: ScaleGattDriver {
    public let id = "renpho-es-wbe28", displayName = "RENPHO ES-WBE28"
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        let qn = ad.serviceUUIDs.contains { ["FFE0", "FFF0"].contains($0.uppercased()) }
        return !qn && ad.name.lowercased().contains("renpho-scale")
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        let u = context.user
        func write(_ service: String, _ characteristic: String, _ bytes: [UInt8]) -> ScaleGattCommand {
            .write(service: service, characteristic: characteristic, bytes: bytes, withResponse: true)
        }
        let height = min(max(Int(u.heightCm), 0), 300)
        return ScaleGattOutput(commands: [
            .subscribe(service: "1805", characteristic: "2A2B"),
            .subscribe(service: "181C", characteristic: "2A9F"),
            .subscribe(service: "1805", characteristic: "FFF1"),
            .subscribe(service: "181B", characteristic: "FFE1"),
            write("1805", "2A2B", Self.currentTimePayload(context.now)),
            write("181B", "FFE2", [0x10, 0x01, 0x00, 0x11]),
            write("181B", "FFE2", [0x03, 0x00, 0x01, 0x04]),
            write("181C", "2A9F", [0x02, 0xAA, 0x0F, 0x27]),
            write("181C", "2A8C", [u.male ? 0 : 1]),
            write("181C", "2A8E", [UInt8(truncatingIfNeeded: height), UInt8(truncatingIfNeeded: height >> 8)]),
            write("181C", "2A80", [UInt8(min(max(u.age, 0), 120))]),
            write("181C", "2AFF", [0x03, 0x00]),
            .read(service: "181B", characteristic: "2A9B"),
            .subscribe(service: "181D", characteristic: "2A9D"),
            .subscribe(service: "181B", characteristic: "2A9C"),
        ])
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard characteristic.uppercased() == "2A9D", bytes.count >= 3, bytes[0] == 0x2E,
              let raw = ScaleBytes.u16le(bytes, 1), raw > 0 else { return ScaleGattOutput() }
        return ScaleGattOutput(measurements: [ScaleMeasurement(weightKg: Double(raw) / 20)])
    }

    static func currentTimePayload(_ now: Date) -> [UInt8] {
        let c = Calendar(identifier: .gregorian)
            .dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: now)
        let year = c.year ?? 0
        let dayOfWeek = (((c.weekday ?? 1) + 5) % 7) + 1
        return [UInt8(truncatingIfNeeded: year), UInt8(truncatingIfNeeded: year >> 8),
                UInt8(truncatingIfNeeded: c.month ?? 0), UInt8(truncatingIfNeeded: c.day ?? 0),
                UInt8(truncatingIfNeeded: c.hour ?? 0), UInt8(truncatingIfNeeded: c.minute ?? 0),
                UInt8(truncatingIfNeeded: c.second ?? 0), UInt8(dayOfWeek), 0, 0]
    }
}

public struct RenphoES26BBDriver: ScaleGattDriver {
    public let id = "renpho-es26bb", displayName = "RENPHO ES-26BB-B / Elis Solar"
    private static let service = "1A10", notify = "2A10", writeCharacteristic = "2A11"

    static let start: [UInt8] = [0x55, 0xAA, 0x90, 0x00, 0x04, 0x01, 0x00, 0x00, 0x00, 0x94]

    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ["ES-26BB-B", "R-A012", "R-A020"].contains(ad.name.trimmingCharacters(in: .whitespaces).uppercased())
    }

    struct LiveFrame: Equatable { let weightX100: Int, resistance: Int }
    struct OfflineRecord: Equatable { let weightX100: Int, resistance: Int, secondsAgo: Int }

    static func parseLiveFrame(_ d: [UInt8]) -> LiveFrame? {
        guard d.count >= 12, d[5] == 0x01 || d[5] == 0x11,
              let w = ScaleBytes.u32be(d, 6), let r = ScaleBytes.u16be(d, 10) else { return nil }
        return LiveFrame(weightX100: w, resistance: r)
    }

    static func parseOfflineRecord(_ d: [UInt8]) -> OfflineRecord? {
        guard d.count >= 15, let w = ScaleBytes.u32be(d, 5), let r = ScaleBytes.u16be(d, 9),
              let s = ScaleBytes.u32be(d, 11) else { return nil }
        return OfflineRecord(weightX100: w, resistance: r, secondsAgo: s)
    }

    static func checksum(_ d: ArraySlice<UInt8>) -> UInt8 { d.reduce(0) { $0 &+ $1 } }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        ScaleGattOutput(commands: [
            .subscribe(service: Self.service, characteristic: Self.notify),
            .write(service: Self.service, characteristic: Self.writeCharacteristic, bytes: Self.start, withResponse: true),
        ])
    }

    public mutating func received(characteristic: String, bytes d: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        guard characteristic.uppercased() == Self.notify, d.count >= 3,
              let last = d.last, last == Self.checksum(d.dropLast()) else { return out }
        switch d[2] {
        case 0x14:
            if let frame = Self.parseLiveFrame(d) {
                if frame.weightX100 > 0 { out.measurements.append(Self.measurement(frame.weightX100, frame.resistance, nil, context.user)) }
            } else if d.count >= 12, let w = ScaleBytes.u32be(d, 6), w > 0 {
                out.liveKg = Double(w) / 100
            }
        case 0x15:
            guard let record = Self.parseOfflineRecord(d) else { return out }
            if record.weightX100 > 0 {
                let date = context.now.addingTimeInterval(-Double(record.secondsAgo))
                out.measurements.append(Self.measurement(record.weightX100, record.resistance, date, context.user))
            }
            var ack: [UInt8] = [0x55, 0xAA, 0x95, 0x00, 0x01, 0x01]
            ack.append(Self.checksum(ack[...]))
            out.commands.append(.write(service: Self.service, characteristic: Self.writeCharacteristic, bytes: ack, withResponse: true))
        default: break
        }
        return out
    }

    static func measurement(_ weightX100: Int, _ resistance: Int, _ date: Date?, _ user: ScaleUser) -> ScaleMeasurement {
        var m = ScaleMeasurement(weightKg: Double(weightX100) / 100)
        m.timestamp = date
        guard resistance > 0 else { return m }
        let w = Float(weightX100) / 100, male = user.male
        let fat = RenphoES26BodyComposition.bodyFatPercent(weightKg: w, heightM: Float(user.heightCm) / 100,
                                                           age: user.age, male: male, resistance: resistance)
        m.resistanceOhm = Double(resistance)
        m.bodyFatPercent = Double(fat)
        m.waterPercent = Double(RenphoES26BodyComposition.waterPercent(fat, male: male))
        m.musclePercent = Double(RenphoES26BodyComposition.skeletalMusclePercent(fat, male: male))
        m.boneKg = Double(RenphoES26BodyComposition.boneMass(weightKg: w, bf: fat, male: male))
        m.fatFreeMassKg = Double(w * (100 - fat) / 100)
        return m
    }
}
