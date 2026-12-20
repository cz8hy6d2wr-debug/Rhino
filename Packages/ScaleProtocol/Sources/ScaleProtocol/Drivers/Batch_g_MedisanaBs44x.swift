import Foundation

public struct MedisanaBs44xDriver: ScaleGattDriver {
    public static let service = "78B2", weightChar = "8A21", featureChar = "8A22", commandChar = "8A81", custom5Char = "8A82"
    public static let epochKey = "epochMode"
    private static let epochOffset = 1_262_304_000
    private static let nearNow = 90 * 24 * 3600
    private enum Epoch { case unix, from2010 }

    public let id = "medisana-bs44x"
    public let displayName: String
    private let predicted: Epoch?
    private var epoch = Epoch.unix
    private var current: ScaleMeasurement?

    private static func classify(_ name: String) -> (epoch: Epoch?, display: String)? {
        let n = name.lowercased()
        if n.hasPrefix("0203b") { return (.unix, "Medisana BS430") }
        if n.hasPrefix("013197") || n.hasPrefix("013198") || n.hasPrefix("0202b6") { return (.from2010, "Medisana BS444/BS440") }
        return nil
    }

    public init(deviceName: String = "") {
        let c = Self.classify(deviceName)
        predicted = c?.epoch
        displayName = c?.display ?? "Medisana BS44x"
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        Self.classify(ad.name) != nil || ad.serviceUUIDs.contains { $0.uppercased() == Self.service }
    }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        current = nil
        switch context.saved[Self.epochKey] {
        case "unix": epoch = .unix
        case "2010": epoch = .from2010
        default: epoch = predicted ?? .unix
        }
        var commands: [ScaleGattCommand] = [.subscribe(service: Self.service, characteristic: Self.featureChar),
                                            .subscribe(service: Self.service, characteristic: Self.weightChar)]
        if context.characteristics.contains(Self.custom5Char) {
            commands.append(.subscribe(service: Self.service, characteristic: Self.custom5Char))
        }
        let now = Int(context.now.timeIntervalSince1970)
        let ts = UInt32(truncatingIfNeeded: epoch == .from2010 ? now - Self.epochOffset : now)
        let time: [UInt8] = [0x02, UInt8(ts & 0xFF), UInt8(ts >> 8 & 0xFF), UInt8(ts >> 16 & 0xFF), UInt8(ts >> 24)]
        commands.append(.write(service: Self.service, characteristic: Self.commandChar, bytes: time, withResponse: true))
        return ScaleGattOutput(commands: commands)
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        switch characteristic.uppercased() {
        case Self.weightChar: parseWeight(bytes, context, &out)
        case Self.featureChar:
            parseFeature(bytes)
            if let m = current { out.measurements = [m] }
            current = nil
        default: break
        }
        return out
    }

    private mutating func parseWeight(_ d: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        guard d.count >= 9, let weight = ScaleBytes.u16le(d, 1), let raw = ScaleBytes.u32le(d, 5) else { return }
        var m = current ?? ScaleMeasurement(weightKg: 0)
        m.weightKg = Double(weight) / 100

        let seconds = mapTimestamp(Int(Int32(truncatingIfNeeded: raw)), context, &out)
        m.timestamp = Date(timeIntervalSince1970: TimeInterval(seconds))
        current = m
    }

    private mutating func parseFeature(_ d: [UInt8]) {
        guard d.count >= 16, var m = current else { return }
        m.bodyFatPercent = tenths(d, 8)
        m.waterPercent = tenths(d, 10)
        m.musclePercent = tenths(d, 12)
        m.boneKg = tenths(d, 14)
        current = m
    }

    private func tenths(_ d: [UInt8], _ offset: Int) -> Double? {
        ScaleBytes.u16le(d, offset).map { Double($0 & 0x0FFF) / 10 }
    }

    private mutating func mapTimestamp(_ raw: Int, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) -> Int {
        let now = Int(context.now.timeIntervalSince1970)
        let unix = raw, from2010 = raw + Self.epochOffset
        let unixNear = abs(unix - now) <= Self.nearNow, from2010Near = abs(from2010 - now) <= Self.nearNow
        if epoch == .unix, !unixNear, from2010Near {
            epoch = .from2010
            out.save[Self.epochKey] = "2010"
        } else if epoch == .from2010, unixNear, !from2010Near {
            epoch = .unix
            out.save[Self.epochKey] = "unix"
        }
        return epoch == .from2010 ? from2010 : unix
    }
}
