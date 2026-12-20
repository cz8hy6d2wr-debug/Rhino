import Foundation

public enum OmronBodyComposition {
    public struct Field: Equatable, Sendable {
        let offset: Int, size: Int, startBit: Int, bitSize: Int
    }

    public struct Profile: Equatable, Sendable {
        public let recordSize: Int
        public let slotBaseAddresses: [Int]
        public let recordsPerSlot: Int
        public let visceralFatStep: Double
        public let hasBodyAge: Bool

        public var userSlotCount: Int { slotBaseAddresses.count }

        public func recordAddress(slot: Int, index: Int) -> Int {
            slotBaseAddresses[slot] + index * recordSize
        }
    }

    public static let profileHBF702T = Profile(recordSize: 48, slotBaseAddresses: [0x02C0, 0x0890, 0x0E60, 0x1430],
                                               recordsPerSlot: 30, visceralFatStep: 0.5, hasBodyAge: true)
    public static let profileHBF32 = Profile(recordSize: 32, slotBaseAddresses: [0x02C0, 0x06A0, 0x0A80, 0x0E60],
                                             recordsPerSlot: 30, visceralFatStep: 1, hasBodyAge: true)
    public static let profileHBF32NoBodyAge = Profile(recordSize: 32, slotBaseAddresses: [0x02C0, 0x06A0, 0x0A80, 0x0E60],
                                                      recordsPerSlot: 30, visceralFatStep: 1, hasBodyAge: false)

    private static let weight = Field(offset: 26, size: 2, startBit: 4, bitSize: 12)
    private static let bodyFat = Field(offset: 2, size: 2, startBit: 6, bitSize: 10)
    private static let visceralFat = Field(offset: 2, size: 2, startBit: 0, bitSize: 6)
    private static let bmr = Field(offset: 4, size: 2, startBit: 4, bitSize: 12)
    private static let skeletalMuscle = Field(offset: 6, size: 2, startBit: 6, bitSize: 10)
    private static let bmi = Field(offset: 8, size: 2, startBit: 6, bitSize: 10)
    private static let bodyAge = Field(offset: 10, size: 1, startBit: 0, bitSize: 7)
    private static let year = Field(offset: 7, size: 1, startBit: 0, bitSize: 6)
    private static let minute = Field(offset: 9, size: 1, startBit: 0, bitSize: 6)
    private static let month = Field(offset: 11, size: 1, startBit: 0, bitSize: 4)
    private static let day = Field(offset: 12, size: 1, startBit: 3, bitSize: 5)
    private static let hour = Field(offset: 12, size: 2, startBit: 6, bitSize: 5)
    private static let second = Field(offset: 13, size: 1, startBit: 0, bitSize: 6)

    public struct Record: Equatable, Sendable {
        public let timestamp: Date
        public let weightKg: Double
        public let bodyFatPercent: Double?
        public let skeletalMusclePercent: Double?
        public let bmi: Double?
        public let bmrKcal: Int?
        public let visceralFatLevel: Double?
        public let bodyAgeYears: Int?
    }

    static func read(_ record: [UInt8], _ field: Field) -> Int {
        guard field.offset + field.size <= record.count else { return 0 }
        var value = 0
        for i in 0..<field.size { value = value << 8 | Int(record[field.offset + i]) }
        return (value >> field.startBit) & ((1 << field.bitSize) - 1)
    }

    public static func decodeRecord(_ record: [UInt8], profile: Profile) -> Record? {
        guard record.count >= profile.recordSize else { return nil }
        let used = record[0..<profile.recordSize]
        if used.allSatisfy({ $0 == 0xFF }) || used.allSatisfy({ $0 == 0 }) { return nil }
        let rawWeight = read(record, weight)
        guard rawWeight != 0, let timestamp = decodeTimestamp(record) else { return nil }
        let rawVisceral = read(record, visceralFat), rawBmr = read(record, bmr), rawAge = read(record, bodyAge)
        return Record(timestamp: timestamp,
                      weightKg: Double(rawWeight) * 0.05,
                      bodyFatPercent: tenths(read(record, bodyFat)),
                      skeletalMusclePercent: tenths(read(record, skeletalMuscle)),
                      bmi: tenths(read(record, bmi)),
                      bmrKcal: rawBmr != 0 ? rawBmr : nil,
                      visceralFatLevel: rawVisceral != 0 ? Double(rawVisceral) * profile.visceralFatStep : nil,
                      bodyAgeYears: profile.hasBodyAge && rawAge != 0 ? rawAge : nil)
    }

    private static func tenths(_ raw: Int) -> Double? { raw != 0 ? Double(raw) / 10 : nil }

    private static func decodeTimestamp(_ r: [UInt8]) -> Date? {
        let parts = DateComponents(year: 2000 + read(r, year), month: read(r, month), day: read(r, day),
                                   hour: read(r, hour), minute: read(r, minute), second: read(r, second))
        guard let mo = parts.month, (1...12).contains(mo), let d = parts.day, (1...31).contains(d),
              let h = parts.hour, (0...23).contains(h), let mi = parts.minute, (0...59).contains(mi),
              let s = parts.second, (0...59).contains(s) else { return nil }

        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: parts) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return back == parts ? date : nil
    }
}

public enum OmronWlpFrame {
    public static let maxReadBlock = 0x20, channelWidth = 16, keySize = 16
    public static let typeStart = 0x8000, typeRead = 0x8100, typeWrite = 0x81C0, typeEnd = 0x8F00
    public static let ackKeyWritten = 0x8000, ackUnlocked = 0x8100, ackKeyProgramming = 0x8200

    public static func bcc(_ bytes: [UInt8], length: Int? = nil) -> UInt8 {
        bytes.prefix(length ?? bytes.count).reduce(0, ^)
    }

    public static func startTransmission() -> [UInt8] { sealed([0x08, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00]) }
    public static func endTransmission() -> [UInt8] { sealed([0x08, 0x0F, 0x00, 0x00, 0x00, 0x00, 0x00]) }

    public static func readEeprom(address: Int, length: Int) -> [UInt8]? {
        guard (1...maxReadBlock).contains(length), (0...0x3FFF).contains(address) else { return nil }
        return sealed([0x08, 0x01, 0x00, UInt8(address >> 8), UInt8(address & 0xFF), UInt8(length), 0x00])
    }

    public static func unlock(key: [UInt8]) -> [UInt8]? { keyCommand(0x01, key) }
    public static func writeKey(_ key: [UInt8]) -> [UInt8]? { keyCommand(0x00, key) }
    public static func enterKeyProgramming() -> [UInt8] { [0x02] + [UInt8](repeating: 0, count: keySize) }

    private static func keyCommand(_ opcode: UInt8, _ key: [UInt8]) -> [UInt8]? {
        key.count == keySize ? [opcode] + key : nil
    }

    private static func sealed(_ frame: [UInt8]) -> [UInt8] { frame + [bcc(frame)] }

    public static func toChannelChunks(_ command: [UInt8]) -> [[UInt8]] {
        stride(from: 0, to: command.count, by: channelWidth).map {
            Array(command[$0..<min($0 + channelWidth, command.count)])
        }
    }

    public static func channelsForFrame(_ frameLength: Int) -> Int { (frameLength + channelWidth - 1) / channelWidth }

    public struct Response: Equatable, Sendable {
        public let type: Int, address: Int, data: [UInt8], result: Int
    }

    public static func parseResponse(_ frame: [UInt8]) -> Response? {
        guard frame.count >= 8 else { return nil }
        let declared = Int(frame[0])
        guard declared >= 8, declared <= frame.count else { return nil }
        let exact = Array(frame[0..<declared])
        guard bcc(exact) == 0 else { return nil }
        let payload = Int(exact[5])

        let data = payload > declared - 8 ? [UInt8](repeating: 0xFF, count: payload) : Array(exact[6..<6 + payload])
        return Response(type: Int(exact[1]) << 8 | Int(exact[2]), address: Int(exact[3]) << 8 | Int(exact[4]),
                        data: data, result: Int(exact[declared - 2]))
    }
}

public struct OmronSlotPreview: Equatable, Sendable {
    public let slot: Int
    public let weightKg: Double
    public let date: Date
}

public struct OmronWlcDriver: ScaleGattDriver {
    public static let service = "ECBE3980-C9A2-11E1-B1BD-0002A5D5C51B"
    public static let unlockChannel = "B305B680-AEE7-11E1-A730-0002A5D5C51B"
    public static let txChannels = ["DB5B55E0-AEE7-11E1-965E-0002A5D5C51B", "E0B8A060-AEE7-11E1-92F4-0002A5D5C51B",
                                    "0AE12B00-AEE8-11E1-A192-0002A5D5C51B", "10E1BA60-AEE8-11E1-89E5-0002A5D5C51B"]
    public static let rxChannels = ["49123040-AEE8-11E1-A74D-0002A5D5C51B", "4D0BF320-AEE8-11E1-A0D9-0002A5D5C51B",
                                    "5128CE60-AEE8-11E1-B84B-0002A5D5C51B", "560F1420-AEE8-11E1-8184-0002A5D5C51B"]
    public static let keyKey = "pairingKey", slotKey = "userSlot", previewsKey = "slotPreviews"
    public static let statusKey = "status", newestKey = "newestRecordTime"

    private static let indexBlockAddress = 0x01A0, indexBlockSize = 8, pointerMask = 0x3F
    private static let responseTimeout: TimeInterval = 8
    private static let localNamePrefix = "blesmart_"

    private typealias Model = (name: String, profile: OmronBodyComposition.Profile)
    private static let byAdvertisedId: [Int: Model] = [
        0x0001_000C: ("Omron HBF-702T", OmronBodyComposition.profileHBF702T),
        0x0001_0011: ("Omron KRD-703T", OmronBodyComposition.profileHBF702T),
        0x0001_040C: ("Omron HBF-702T", OmronBodyComposition.profileHBF702T),
        0x0001_0009: ("Omron HBF-227T", OmronBodyComposition.profileHBF32),
        0x0001_000B: ("Omron HBF-228T", OmronBodyComposition.profileHBF32),
        0x0001_000D: ("Omron HBF-230T", OmronBodyComposition.profileHBF32),
        0x0001_0408: ("Omron HBF-222T", OmronBodyComposition.profileHBF32),
        0x0001_0110: ("Omron BCM-500", OmronBodyComposition.profileHBF32NoBodyAge),
        0x0001_0208: ("Omron VIVA", OmronBodyComposition.profileHBF32NoBodyAge),
    ]
    private static let byDeviceName: [String: Model] = [
        "hbf-702t": ("Omron HBF-702T", OmronBodyComposition.profileHBF702T),
        "krd-703t": ("Omron KRD-703T", OmronBodyComposition.profileHBF702T),
        "hbf-227t": ("Omron HBF-227T", OmronBodyComposition.profileHBF32),
        "hbf-228t": ("Omron HBF-228T", OmronBodyComposition.profileHBF32),
        "hbf-230t": ("Omron HBF-230T", OmronBodyComposition.profileHBF32),
        "hbf-222t": ("Omron HBF-222T", OmronBodyComposition.profileHBF32),
        "bcm-500": ("Omron BCM-500", OmronBodyComposition.profileHBF32NoBodyAge),
        "viva": ("Omron VIVA", OmronBodyComposition.profileHBF32NoBodyAge),
    ]

    public static func modelFor(_ deviceName: String) -> (name: String, profile: OmronBodyComposition.Profile)? {
        let name = deviceName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.hasPrefix(localNamePrefix) {
            let ids = name.dropFirst(localNamePrefix.count)
            guard ids.count >= 8, let id = Int(ids.prefix(8), radix: 16) else { return nil }
            return byAdvertisedId[id]
        }
        return byDeviceName[name]
    }

    private enum Phase { case idle, unlocking, enteringKeyProgramming, writingKey, startingSession, reading, endingSession, finished }
    private enum ReadPurpose { case index, probe(slot: Int), records }

    public let id = "omron-wlc"
    public let displayName: String
    private let deviceName: String
    private var profile = OmronBodyComposition.profileHBF702T
    private var phase = Phase.idle
    private var rx = [[UInt8]?](repeating: nil, count: 4)
    private var readAddress = 0, readLength = 0, readCursor = 0
    private var readBuffer: [UInt8] = []
    private var purpose = ReadPurpose.records
    private var previews: [OmronSlotPreview] = []
    private var pointers: [Int] = []
    private var slot = -1
    private var pendingKey: [UInt8] = []

    public init(deviceName: String = "") {
        self.deviceName = deviceName
        displayName = Self.modelFor(deviceName)?.name ?? "Omron body composition monitor"
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool { Self.modelFor(ad.name) != nil }

    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        self = Self(deviceName: deviceName)
        var out = ScaleGattOutput()

        guard let model = Self.modelFor(deviceName) else { return fail("unknown-model", out) }
        profile = model.profile
        guard context.characteristics.contains(Self.unlockChannel) else { return fail("service-missing", out) }

        out.commands.append(.subscribe(service: Self.service, characteristic: Self.unlockChannel))
        out.commands += Self.rxChannels.map { .subscribe(service: Self.service, characteristic: $0) }
        slot = context.saved[Self.slotKey].flatMap { Int($0) } ?? -1

        if let hex = context.saved[Self.keyKey], hex.count == OmronWlpFrame.keySize * 2,
           case let key = ScaleBytes.hex(hex), let unlock = OmronWlpFrame.unlock(key: key) {
            phase = .unlocking
            out.commands.append(writeUnlock(unlock))
        } else {
            enterKeyProgramming(&out)
        }
        return armed(out)
    }

    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        var out = ScaleGattOutput()
        let c = characteristic.uppercased()
        if c == Self.unlockChannel {
            handleUnlock(bytes, &out)
        } else if let channel = Self.rxChannels.firstIndex(of: c) {
            rx[channel] = bytes
            if let frame = assembleFrame(), let response = OmronWlpFrame.parseResponse(frame) {
                handle(response, context, &out)
            }
        }
        return armed(out)
    }

    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        guard phase != .finished, phase != .idle else { return ScaleGattOutput() }
        return fail("timeout", ScaleGattOutput())
    }

    public static func slotPreviews(in saved: [String: String]) -> [OmronSlotPreview] {
        (saved[previewsKey] ?? "").split(separator: ";").compactMap { entry in
            let p = entry.split(separator: ",")
            guard p.count == 3, let s = Int(p[0]), let kg = Double(p[1]), let t = Double(p[2]) else { return nil }
            return OmronSlotPreview(slot: s, weightKg: kg, date: Date(timeIntervalSince1970: t))
        }
    }

    private mutating func handleUnlock(_ data: [UInt8], _ out: inout ScaleGattOutput) {
        guard let ack = ScaleBytes.u16be(data, 0) else { return }
        switch phase {
        case .unlocking:

            if ack == OmronWlpFrame.ackUnlocked { openSession(&out) } else { enterKeyProgramming(&out) }
        case .enteringKeyProgramming:
            guard ack == OmronWlpFrame.ackKeyProgramming else { out = fail("needs-pairing-mode", out); return }
            var generator = SystemRandomNumberGenerator()
            pendingKey = (0..<OmronWlpFrame.keySize).map { _ in UInt8.random(in: 0...255, using: &generator) }
            phase = .writingKey
            if let write = OmronWlpFrame.writeKey(pendingKey) { out.commands.append(writeUnlock(write)) }
        case .writingKey:
            guard ack == OmronWlpFrame.ackKeyWritten else { out = fail("pairing-failed", out); return }
            out.save[Self.keyKey] = pendingKey.map { String(format: "%02x", $0) }.joined()
            out.save[Self.statusKey] = "paired"
            openSession(&out)
        default:
            break
        }
    }

    private mutating func enterKeyProgramming(_ out: inout ScaleGattOutput) {
        phase = .enteringKeyProgramming
        out.save[Self.statusKey] = "needs-pairing-mode"
        out.commands.append(writeUnlock(OmronWlpFrame.enterKeyProgramming()))
    }

    private mutating func openSession(_ out: inout ScaleGattOutput) {
        phase = .startingSession
        send(OmronWlpFrame.startTransmission(), &out)
    }

    private mutating func handle(_ response: OmronWlpFrame.Response, _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        switch phase {
        case .startingSession:
            guard response.type == OmronWlpFrame.typeStart else { out = fail("session-failed", out); return }
            if (0..<profile.userSlotCount).contains(slot) {
                startReadout(&out)
            } else {
                beginRead(address: Self.indexBlockAddress, length: Self.indexBlockSize, purpose: .index, &out)
            }
        case .reading:
            guard response.type == OmronWlpFrame.typeRead else { out = fail("read-failed", out); return }
            consumeChunk(response.data, context, &out)
        case .endingSession:
            phase = .finished
            out.finished = true
        default:
            break
        }
    }

    private func decodePointers(_ block: [UInt8]) -> [Int] {
        guard block.count >= profile.userSlotCount else { return [] }
        return (0..<profile.userSlotCount).map {
            let pointer = Int(block[$0]) & Self.pointerMask
            return pointer > profile.recordsPerSlot ? -1 : (pointer - 1 + profile.recordsPerSlot) % profile.recordsPerSlot
        }
    }

    private mutating func probe(from start: Int, _ out: inout ScaleGattOutput) {
        for candidate in start..<max(start, profile.userSlotCount) {
            let newest = candidate < pointers.count ? pointers[candidate] : -1
            guard newest >= 0 else { continue }
            beginRead(address: profile.recordAddress(slot: candidate, index: newest), length: profile.recordSize,
                      purpose: .probe(slot: candidate), &out)
            return
        }

        out.save[Self.previewsKey] = previews.map { "\($0.slot),\($0.weightKg),\($0.date.timeIntervalSince1970)" }.joined(separator: ";")
        out.save[Self.statusKey] = "choose-slot"
        closeSession(&out)
    }

    private mutating func startReadout(_ out: inout ScaleGattOutput) {
        beginRead(address: profile.recordAddress(slot: slot, index: 0), length: profile.recordSize * profile.recordsPerSlot,
                  purpose: .records, &out)
    }

    private mutating func closeSession(_ out: inout ScaleGattOutput) {
        phase = .endingSession
        send(OmronWlpFrame.endTransmission(), &out)
    }

    private mutating func beginRead(address: Int, length: Int, purpose: ReadPurpose, _ out: inout ScaleGattOutput) {
        phase = .reading
        readAddress = address; readLength = length; readCursor = 0; readBuffer = []
        self.purpose = purpose
        requestChunk(&out)
    }

    private func requestChunk(_ out: inout ScaleGattOutput) {
        let chunk = min(OmronWlpFrame.maxReadBlock, readLength - readCursor)
        if let command = OmronWlpFrame.readEeprom(address: readAddress + readCursor, length: chunk) { send(command, &out) }
    }

    private mutating func consumeChunk(_ data: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        let expected = min(OmronWlpFrame.maxReadBlock, readLength - readCursor)
        guard expected > 0 else { return }

        readBuffer += data.prefix(expected)
        readBuffer += [UInt8](repeating: 0xFF, count: max(0, expected - data.count))
        readCursor += expected
        if readCursor < readLength { requestChunk(&out); return }

        switch purpose {
        case .index:
            pointers = decodePointers(readBuffer)
            previews = []
            probe(from: 0, &out)
        case .probe(let probed):
            if let r = OmronBodyComposition.decodeRecord(readBuffer, profile: profile) {
                previews.append(OmronSlotPreview(slot: probed, weightKg: r.weightKg, date: r.timestamp))
            }
            probe(from: probed + 1, &out)
        case .records:
            publish(readBuffer, context, &out)
            closeSession(&out)
        }
    }

    private func publish(_ raw: [UInt8], _ context: ScaleGattContext, _ out: inout ScaleGattOutput) {
        let known = context.saved[Self.newestKey].flatMap { Double($0) }
        let fresh = stride(from: 0, through: raw.count - profile.recordSize, by: profile.recordSize)
            .compactMap { OmronBodyComposition.decodeRecord(Array(raw[$0..<$0 + profile.recordSize]), profile: profile) }
            .filter { known == nil || $0.timestamp.timeIntervalSince1970 > known! }
            .sorted { $0.timestamp < $1.timestamp }
        out.measurements = fresh.map { r in
            var m = ScaleMeasurement(weightKg: r.weightKg)
            m.timestamp = r.timestamp
            m.bodyFatPercent = r.bodyFatPercent
            m.musclePercent = r.skeletalMusclePercent
            m.visceralFat = r.visceralFatLevel
            m.basalMetabolismKcal = r.bmrKcal.map(Double.init)
            return m
        }
        if let newest = fresh.last { out.save[Self.newestKey] = String(newest.timestamp.timeIntervalSince1970) }
        out.save[Self.statusKey] = "ok"
    }

    private func send(_ command: [UInt8], _ out: inout ScaleGattOutput) {
        for (i, chunk) in OmronWlpFrame.toChannelChunks(command).enumerated() where i < Self.txChannels.count {
            out.commands.append(.write(service: Self.service, characteristic: Self.txChannels[i], bytes: chunk, withResponse: true))
        }
    }

    private func writeUnlock(_ payload: [UInt8]) -> ScaleGattCommand {
        .write(service: Self.service, characteristic: Self.unlockChannel, bytes: payload, withResponse: true)
    }

    private mutating func assembleFrame() -> [UInt8]? {
        guard let first = rx[0], let length = first.first.map(Int.init) else { return nil }
        let needed = OmronWlpFrame.channelsForFrame(length)
        guard needed <= rx.count else { rx = [[UInt8]?](repeating: nil, count: 4); return nil }
        for i in 0..<needed where rx[i] == nil { return nil }
        let frame = (0..<needed).flatMap { rx[$0] ?? [] }
        rx = [[UInt8]?](repeating: nil, count: 4)
        return frame.count >= length ? Array(frame[0..<length]) : nil
    }

    private func armed(_ output: ScaleGattOutput) -> ScaleGattOutput {
        var out = output
        if phase != .finished, phase != .idle { out.wakeAfter = Self.responseTimeout }
        return out
    }

    private mutating func fail(_ status: String, _ output: ScaleGattOutput) -> ScaleGattOutput {
        var out = output
        phase = .finished
        out.save[Self.statusKey] = status
        out.finished = true
        return out
    }
}
