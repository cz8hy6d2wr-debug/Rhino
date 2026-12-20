import Foundation

public struct SoehnleLib: Sendable {
    public let isMale: Bool, age: Int, height: Double, activityLevel: Int

    public init(isMale: Bool, age: Int, height: Double, activityLevel: Int) {
        self.isMale = isMale; self.age = age; self.height = height; self.activityLevel = activityLevel
    }

    public func fat(weight: Double, imp50: Double) -> Double {
        var correction = 0.0
        switch activityLevel {
        case 4: correction = isMale ? 2.5 : 2.3
        case 5: correction = isMale ? 4.3 : 4.1
        default: break
        }
        let sex = isMale ? 0.250 : 0.214, divisor = isMale ? 65.5 : 55.1
        return 1.847 * weight * 10000 / (height * height) + sex * Double(age) + 0.062 * imp50 - (divisor - correction)
    }

    public func bodyMassIndex(weight: Double) -> Double { 10000 * weight / (height * height) }

    public func water(weight: Double, imp50: Double) -> Double {
        var correction = 0.0
        switch activityLevel {
        case 1, 2, 3: correction = isMale ? 2.83 : 0
        case 4: correction = isMale ? 3.93 : 0.4
        case 5: correction = isMale ? 5.33 : 1.4
        default: break
        }
        return (0.3674 * height * height / imp50 + 0.17530 * weight - 0.11 * Double(age) + (6.53 + correction)) / weight * 100
    }

    public func muscle(weight: Double, imp50: Double, imp5: Double) -> Double {
        var correction = 0.0
        switch activityLevel {
        case 1, 2, 3: correction = isMale ? 3.6224 : 0
        case 4: correction = isMale ? 4.3904 : 0
        case 5: correction = isMale ? 5.4144 : 1.664
        default: break
        }
        return ((0.47027 / imp50 - 0.24196 / imp5) * height * height + 0.13796 * weight - 0.1152 * Double(age) + (5.12 + correction)) / weight * 100
    }
}

public struct SoehnleDriver: ScaleGattDriver {
    public static let batteryService = "180F", batteryChar = "2A19"
    public static let timeService = "1805", timeChar = "2A2B"
    public static let userService = "181C", controlPoint = "2A9F", ageChar = "2A80", genderChar = "2A8C", heightChar = "2A8E"
    public static let service = "352E3000-28E9-40B8-A361-6DB4CCA4147C"
    public static let charA = "352E3001-28E9-40B8-A361-6DB4CCA4147C"
    public static let charB = "352E3004-28E9-40B8-A361-6DB4CCA4147C"
    public static let commandChar = "352E3002-28E9-40B8-A361-6DB4CCA4147C"
    public static let indexKey = "scaleIndex", allowRegisterKey = "allowRegister", statusKey = "status"

    public let id = "soehnle", displayName = "Soehnle Scale"
    private var ownIndex: Int?
    private var mayRegister = false
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ["Shape200", "Shape100", "Shape50", "Style100"].contains { ad.name.hasPrefix($0) }
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        ownIndex = context.saved[Self.indexKey].flatMap { Int($0) }.flatMap { (1...7).contains($0) ? $0 : nil }
        mayRegister = context.saved[Self.allowRegisterKey] == "true"
        guard ownIndex != nil || mayRegister else { return Self.needsConsent() }

        var commands: [ScaleGattCommand] = [
            .subscribe(service: Self.batteryService, characteristic: Self.batteryChar),
            .read(service: Self.batteryService, characteristic: Self.batteryChar),
            .write(service: Self.timeService, characteristic: Self.timeChar, bytes: Self.currentTime(context.now), withResponse: true),
            .subscribe(service: Self.userService, characteristic: Self.controlPoint),
        ]
        if let index = ownIndex {
            commands.append(Self.controlPointWrite([0x02, UInt8(index), 0x00, 0x00]))
        } else {
            commands.append(Self.controlPointWrite([0x01, 0x00, 0x00]))
        }
        return ScaleGattOutput(commands: commands)
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        switch characteristic.uppercased() {
        case Self.charA: return handleHistory(bytes, context)
        case Self.controlPoint: return handleControlPoint(bytes, context)
        default: return ScaleGattOutput()
        }
    }

    private mutating func handleControlPoint(_ value: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard value.count >= 3, value[0] == 0x20 else { return ScaleGattOutput() }
        switch value[1] {
        case 0x01:
            guard value.count >= 4 else { return ScaleGattOutput() }
            let index = Int(value[3])
            guard value[2] == 0x01, (1...7).contains(index) else {
                return ScaleGattOutput(save: [Self.statusKey: "user-create-failed"], finished: true)
            }
            ownIndex = index
            return ScaleGattOutput(commands: afterUserAccepted(index, context),
                                   save: [Self.indexKey: String(index), Self.statusKey: "step-on-for-reference"])
        case 0x02:
            if value[2] == 0x01, let index = ownIndex {
                return ScaleGattOutput(commands: afterUserAccepted(index, context))
            }
            ownIndex = nil
            guard mayRegister else { return Self.needsConsent() }
            return ScaleGattOutput(commands: [Self.controlPointWrite([0x01, 0x00, 0x00])])
        default:
            return ScaleGattOutput()
        }
    }

    private func afterUserAccepted(_ index: Int, _ context: ScaleGattContext) -> [ScaleGattCommand] {
        let height = Int(context.user.heightCm)
        return [
            .write(service: Self.userService, characteristic: Self.ageChar, bytes: [UInt8(truncatingIfNeeded: context.user.age)], withResponse: true),
            .write(service: Self.userService, characteristic: Self.genderChar, bytes: [context.user.male ? 0x00 : 0x01], withResponse: true),
            .write(service: Self.userService, characteristic: Self.heightChar,
                   bytes: [UInt8(truncatingIfNeeded: height), UInt8(truncatingIfNeeded: height >> 8)], withResponse: true),
            .subscribe(service: Self.service, characteristic: Self.charA),
            .subscribe(service: Self.service, characteristic: Self.charB),
            .write(service: Self.service, characteristic: Self.commandChar, bytes: [0x09, UInt8(index)], withResponse: true),
        ]
    }

    private func handleHistory(_ v: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        guard v.count == 15, v[0] == 0x09, Int(v[1]) == ownIndex,
              let year = ScaleBytes.u16be(v, 2), let rawWeight = ScaleBytes.u16be(v, 9),
              let imp5 = ScaleBytes.u16be(v, 11), let imp50 = ScaleBytes.u16be(v, 13), rawWeight > 0 else { return ScaleGattOutput() }
        let parts = DateComponents(year: year, month: Int(v[4]), day: Int(v[5]), hour: Int(v[6]), minute: Int(v[7]), second: Int(v[8]))
        guard let date = Calendar(identifier: .gregorian).date(from: parts) else { return ScaleGattOutput() }

        let weight = Double(rawWeight) / 10
        var m = ScaleMeasurement(weightKg: weight)
        m.timestamp = date

        let lib = SoehnleLib(isMale: context.user.male, age: context.user.age, height: context.user.heightCm, activityLevel: 0)
        if imp50 > 0 {
            m.waterPercent = Self.finite(lib.water(weight: weight, imp50: Double(imp50)))
            m.bodyFatPercent = Self.finite(lib.fat(weight: weight, imp50: Double(imp50)))
            if imp5 > 0 { m.musclePercent = Self.finite(lib.muscle(weight: weight, imp50: Double(imp50), imp5: Double(imp5))) }
        }
        return ScaleGattOutput(measurements: [m])
    }

    private static func finite(_ value: Double) -> Double? { value.isFinite ? value : nil }

    private static func needsConsent() -> ScaleGattOutput {
        ScaleGattOutput(save: [statusKey: "needs-registration-consent"], finished: true)
    }

    private static func controlPointWrite(_ bytes: [UInt8]) -> ScaleGattCommand {
        .write(service: userService, characteristic: controlPoint, bytes: bytes, withResponse: true)
    }

    static func currentTime(_ now: Date) -> [UInt8] {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: now)
        let year = c.year ?? 0
        return [UInt8(truncatingIfNeeded: year), UInt8(truncatingIfNeeded: year >> 8)]
            + [c.month, c.day, c.hour, c.minute, c.second, c.weekday].map { UInt8(truncatingIfNeeded: $0 ?? 0) } + [0]
    }
}
