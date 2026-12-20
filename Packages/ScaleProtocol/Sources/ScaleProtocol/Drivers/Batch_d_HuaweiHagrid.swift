import Foundation

struct HuaweiHagridCore: Sendable {
    private enum Svc {
        static let userData = "181C", currentTime = "1805", bodyComposition = "181B", weightScale = "181D"
    }
    enum Chr {
        static let requestAuth = "02B2A08E-F8B0-4047-B1FD-F4E0EFEEE679"
        static let authToken = "32330A04-15D9-421A-91C5-2A2D5C7525C9"
        static let sendWorkKey = "A3D330F8-B84F-4F48-A78C-F8D1E33B597A"
        static let bindRequest = "42596CBE-D291-4DA3-8CA6-D1AE5D1C9174"
        static let setUserInfo = "8CC61D7D-66C0-4802-89C3-38C5A163592E"
        static let getManagerInfo = "4338C65E-ED8E-4085-BBEA-A25E33CA6B54"
        static let currentTime = "2A2B"
        static let productInfo = "75143E79-F878-4A00-A628-EDC40509DE7E"
        static let scaleVersion = "1F5D3D5C-496D-4290-AF03-C7A8D5419741"
        static let weightUnit = "7E6DBC73-42E7-45B9-A6EC-6AA2D7834695"
        static let statusPoll = "BFC36F6E-4150-4A4B-9052-3D359E52962E"
        static let statusResult = "BA216311-1787-472B-BEF6-3EB29E62293E"
        static let weight = "2A9D"
        static let bodyComposition = "2A9C"
        static let realtimeWeight = "46797C17-D639-488D-9476-4789E8472878"
        static let historyWeight = "0212F42A-5F19-4BC1-BA52-D7EC7CCB71A4"
    }
    private enum Handshake { case idle, probeOnly, waitingChallenge, tokenSent, workKeySent, userInfoSent, ready, failed }
    private enum Timer { case managerInfo, userInfoAck, statusPoll, history, rearm }

    private static let managerInfoTimeout = 2.5, userInfoAckTimeout = 3.0, pollInterval = 3.0
    private static let maxStatusPolls = 30, maxHistoryRecords = 64, historyDelay = 0.25

    private static let markers = [
        "HUAWEI SCALE 2 PRO", "HAG-B19", "HAGRID-B19", "HUAWEI SCALE 3 PRO", "HAGRID-B29", "HAGRID2021-B19",
        "HUAWEI SCALE 3", "HEM-B19", "HERM-B19", "HONOR SCALE 2", "LUP-B19", "LUPIN-B19HN", "DOBBY-B19",
        "M00F", "M00D", "M0CJ", "N001", "007B",
    ]

    private(set) var profile: HuaweiHagridWspLib.ProductProfile

    var queuedRandom: [[UInt8]] = []

    private var accumulators: [String: HuaweiHagridWspLib.FrameAccumulator] = [:]
    private var secrets: HuaweiHagridWspLib.Secrets?
    private var randA: [UInt8]?, randB: [UInt8]?
    private var session: HuaweiHagridWspLib.Session?
    private var state = Handshake.idle
    private var managerHuid: String?
    private var profileSyncPending = false
    private var historyCount = 0
    private var publishedHistory = Set<String>()
    private var pollingActive = false, pollCount = 0
    private var statusReady = false, postReadsStarted = false
    private var pendingRealtime: HuaweiHagridWspLib.WeightMeasurement?
    private var cycleCompleted = false, published = false
    private var rearmActive = false
    private var timer: Timer?
    private var out = ScaleGattOutput()
    private var context = ScaleGattContext(user: ScaleUser(age: 0, male: true, heightCm: 0))

    init(marker: String?) { profile = HuaweiHagridWspLib.productProfile(marker: marker) }

    static func marker(in ad: ScaleAdvertisement) -> String? {
        func ascii(_ b: [UInt8]) -> String { String(b.map { (0x20...0x7E).contains($0) ? Character(UnicodeScalar($0)) : " " }) }
        func find(_ text: String) -> String? {
            let upper = text.uppercased()
            return markers.first { upper.contains($0) }
        }
        if let m = find(ad.name) { return m }
        for (_, bytes) in ad.manufacturerData.sorted(by: { $0.key < $1.key }) { if let m = find(ascii(bytes)) { return m } }
        for (_, bytes) in ad.serviceData.sorted(by: { $0.key < $1.key }) { if let m = find(ascii(bytes)) { return m } }
        return nil
    }

    private var isScale3: Bool { profile.family == .scale3 }

    private func has(_ characteristic: String) -> Bool {
        context.characteristics.contains { $0.uppercased() == characteristic }
    }

    private mutating func nextRandom() -> [UInt8] {
        if !queuedRandom.isEmpty { return queuedRandom.removeFirst() }
        var generator = SystemRandomNumberGenerator()
        return (0..<16).map { _ in UInt8.random(in: 0...255, using: &generator) }
    }

    private static func secret(_ saved: [String: String], _ key: String) -> [UInt8]? {
        let hex = (saved[key] ?? "").filter(\.isHexDigit)
        return hex.count == 32 ? ScaleBytes.hex(hex) : nil
    }

    private mutating func setTimer(_ kind: Timer, after: TimeInterval) {
        timer = kind
        out.wakeAfter = after
    }

    private mutating func writePlain(_ svc: String, _ chr: String, _ payload: [UInt8]) {
        guard has(chr) else { return }
        writeFrames(svc, chr, HuaweiHagridWspLib.buildWriteFrames(payload))
    }

    private mutating func writeFrames(_ svc: String, _ chr: String, _ frames: [[UInt8]]) {
        guard has(chr) else { return }
        for frame in frames { out.commands.append(.write(service: svc, characteristic: chr, bytes: frame, withResponse: true)) }
    }

    mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput {
        self.context = context
        out = ScaleGattOutput()
        accumulators = [:]; randA = nil; randB = nil; session = nil
        timer = nil; pollingActive = false; pollCount = 0; rearmActive = false
        if let cak = Self.secret(context.saved, HuaweiKeys.cak), let c1 = Self.secret(context.saved, HuaweiKeys.c1),
           let c2 = Self.secret(context.saved, HuaweiKeys.c2) {
            secrets = HuaweiHagridWspLib.Secrets(cak: cak, c1: c1, c2: c2)
            state = .waitingChallenge
        } else {
            secrets = nil
            state = .probeOnly
        }
        managerHuid = nil; profileSyncPending = false; historyCount = 0; publishedHistory = []
        postReadsStarted = false; pendingRealtime = nil; cycleCompleted = false; published = false; statusReady = false

        for (svc, chr) in [
            (Svc.userData, Chr.requestAuth), (Svc.userData, Chr.authToken), (Svc.userData, Chr.sendWorkKey),
            (Svc.userData, Chr.bindRequest), (Svc.userData, Chr.setUserInfo), (Svc.userData, Chr.getManagerInfo),
            (Svc.currentTime, Chr.currentTime), (Svc.currentTime, Chr.productInfo), (Svc.currentTime, Chr.scaleVersion),
            (Svc.currentTime, Chr.weightUnit), (Svc.currentTime, Chr.statusPoll), (Svc.currentTime, Chr.statusResult),
            (Svc.bodyComposition, Chr.bodyComposition), (Svc.weightScale, Chr.weight),
            (Svc.bodyComposition, Chr.realtimeWeight), (Svc.bodyComposition, Chr.historyWeight),
        ] where has(chr) {
            out.commands.append(.subscribe(service: svc, characteristic: chr))
        }
        writePlain(Svc.userData, Chr.requestAuth, [])
        if secrets == nil { writePlain(Svc.currentTime, Chr.currentTime, huaweiClockPayload(context.now)) }
        return take()
    }

    mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        self.context = context
        out = ScaleGattOutput()
        let chr = characteristic.uppercased()
        if HuaweiHagridWspLib.hasNotificationPrefix(bytes) {
            var accumulator = accumulators[chr] ?? HuaweiHagridWspLib.FrameAccumulator()
            let payload = accumulator.ingest(bytes)
            accumulators[chr] = accumulator
            if let payload { handleWsp(chr, payload, encrypted: accumulator.lastCompletedEncrypted) }
        } else {
            handleRaw(chr, bytes)
        }
        return take()
    }

    mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput {
        self.context = context
        out = ScaleGattOutput()
        let fired = timer
        timer = nil
        switch fired {
        case .managerInfo:
            if profileSyncPending {
                profileSyncPending = false
                beginUserProfileSync()
            }
        case .userInfoAck:
            if state == .userInfoSent {
                state = .ready
                sendPostUserReads()
            }
        case .statusPoll:
            guard pollingActive, !statusReady else { break }
            sendStatusPoll()
            if pollCount >= Self.maxStatusPolls {
                sendMeasurementDataRequests()
            } else {
                setTimer(.statusPoll, after: Self.pollInterval)
            }
        case .history:
            if state == .ready, cycleCompleted { writePlain(Svc.bodyComposition, Chr.historyWeight, []) }
            if rearmActive { setTimer(.rearm, after: Self.pollInterval - Self.historyDelay) }
        case .rearm:
            guard rearmActive, state == .ready, cycleCompleted else { break }
            writePlain(Svc.currentTime, Chr.statusPoll, [])
            setTimer(.rearm, after: Self.pollInterval)
        case nil:
            break
        }
        return take()
    }

    private mutating func take() -> ScaleGattOutput {
        defer { out = ScaleGattOutput() }
        return out
    }

    private mutating func handleWsp(_ chr: String, _ raw: [UInt8], encrypted: Bool) {
        let payload: [UInt8]
        if encrypted {
            guard let session, let plain = HuaweiHagridWspLib.decryptPayload(raw, key: session.workKey) else { return }
            payload = plain
        } else {
            payload = raw
        }
        switch chr {
        case Chr.realtimeWeight, Chr.bindRequest, Chr.bodyComposition, Chr.weight: handleRealtime(payload)
        case Chr.requestAuth: handleAuthChallenge(payload)
        case Chr.authToken: handleAuthResponse(payload)
        case Chr.sendWorkKey: handleWorkKeyAck(payload)
        case Chr.setUserInfo: handleUserInfoAck()
        case Chr.getManagerInfo: handleManagerInfo(payload)
        case Chr.productInfo: handleProductInfo(payload)
        case Chr.statusPoll, Chr.statusResult: handleStatus(payload)
        case Chr.historyWeight: handleHistory(payload)
        default: break
        }
    }

    private mutating func handleRaw(_ chr: String, _ payload: [UInt8]) {
        switch chr {
        case Chr.weight: handleStandardWeight(payload)
        case Chr.bodyComposition: handleStandardBodyComposition(payload)
        case Chr.realtimeWeight, Chr.bindRequest: handleRealtime(payload)
        case Chr.setUserInfo: handleUserInfoAck()
        case Chr.getManagerInfo: handleManagerInfo(payload)
        case Chr.productInfo: handleProductInfo(payload)
        case Chr.statusPoll, Chr.statusResult: handleStatus(payload)
        case Chr.historyWeight: handleHistory(payload)
        default: break
        }
    }

    private mutating func handleAuthChallenge(_ payload: [UInt8]) {

        guard payload.count >= 16 else { return }
        guard let secrets else {
            writePlain(Svc.bodyComposition, Chr.realtimeWeight, [])
            return
        }
        let a = Array(payload[..<16]), b = nextRandom()
        randA = a; randB = b
        state = .tokenSent
        writePlain(Svc.userData, Chr.authToken, HuaweiHagridWspLib.buildAuthTokenPayload(randA: a, randB: b, cak: secrets.cak))
    }

    private mutating func handleAuthResponse(_ payload: [UInt8]) {
        guard let secrets, let a = randA, let b = randB else { return }
        guard HuaweiHagridWspLib.isValidAuthResponse(payload, randA: a, randB: b, cak: secrets.cak),
              let c3 = context.saved[HuaweiKeys.address].flatMap(HuaweiHagridWspLib.c3(fromAddress:)),
              let rootKey = HuaweiHagridWspLib.deriveRootKey(c1: secrets.c1, c2: secrets.c2, c3: c3) else {
            state = .failed
            return
        }
        let workKey = nextRandom(), iv = nextRandom()
        session = HuaweiHagridWspLib.Session(rootKey: rootKey, workKey: workKey)
        state = .workKeySent
        writeFrames(Svc.userData, Chr.sendWorkKey, HuaweiHagridWspLib.buildEncryptedWriteFrames(workKey, key: rootKey, iv: iv))
    }

    private mutating func handleWorkKeyAck(_ payload: [UInt8]) {
        guard payload.first == 0x00 else {
            state = .failed
            return
        }
        writePlain(Svc.currentTime, Chr.currentTime, huaweiClockPayload(context.now))
        guard has(Chr.getManagerInfo) else {
            beginUserProfileSync()
            return
        }
        profileSyncPending = true
        writePlain(Svc.userData, Chr.getManagerInfo, [])
        setTimer(.managerInfo, after: Self.managerInfoTimeout)
    }

    private mutating func beginUserProfileSync() {
        guard sendEncryptedUserInfo() else {
            state = .ready
            sendPostUserReads()
            return
        }
        state = .userInfoSent
        setTimer(.userInfoAck, after: Self.userInfoAckTimeout)
    }

    private mutating func sendEncryptedUserInfo() -> Bool {
        guard let session, has(Chr.setUserInfo) else { return false }
        let plain = HuaweiHagridWspLib.buildUserInfoPayload(buildUserInfo())
        let iv = nextRandom()
        writeFrames(Svc.userData, Chr.setUserInfo, HuaweiHagridWspLib.buildEncryptedWriteFrames(plain, key: session.workKey, iv: iv))
        return true
    }

    private func buildUserInfo() -> HuaweiHagridWspLib.UserInfo {
        let user = context.user
        let weight = context.saved[HuaweiKeys.lastWeightKg].flatMap(Float.init).flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
        let height = user.heightCm.isFinite && user.heightCm > 0 ? Int(min(user.heightCm.rounded(), 65535)) : 0

        let gender = isScale3 ? (user.male ? 1 : 0) : (user.male ? 0 : 1)
        let slot = context.saved[HuaweiKeys.userSlot].flatMap(Int.init) ?? 1
        let compact = (context.saved[HuaweiKeys.address] ?? "").filter { $0 != ":" && $0 != "-" }.uppercased()
        let huid = managerHuid.flatMap { $0.isEmpty ? nil : $0 } ?? "openscale:\(compact.count == 12 ? compact : "000000000000")"
        return HuaweiHagridWspLib.UserInfo(
            huid: huid, uid: "u:" + String(format: "%08X", UInt32(truncatingIfNeeded: slot)), gender: gender,
            ageYears: min(max(user.age, 0), 255), heightCm: height, weightKg: weight)
    }

    private mutating func handleUserInfoAck() {
        guard state == .userInfoSent else { return }
        state = .ready
        sendPostUserReads()
    }

    private mutating func sendPostUserReads() {
        postReadsStarted = false; statusReady = false; cycleCompleted = false; pendingRealtime = nil
        sendRealtimeRequest()
        startStatusPolling()
        writePlain(Svc.currentTime, Chr.productInfo, [])
        writePlain(Svc.userData, Chr.getManagerInfo, [])
        writePlain(Svc.currentTime, Chr.scaleVersion, [])
        writePlain(Svc.currentTime, Chr.weightUnit, [])
    }

    private mutating func handleManagerInfo(_ payload: [UInt8]) {
        guard let huid = HuaweiHagridWspLib.parseManagerHuid(payload) else { return }
        managerHuid = huid
        if profileSyncPending {
            profileSyncPending = false
            beginUserProfileSync()
        }
    }

    private mutating func handleProductInfo(_ payload: [UInt8]) {
        guard let id = HuaweiHagridWspLib.parseProductId(payload) else { return }
        let reported = HuaweiHagridWspLib.productProfile(marker: id)

        if !profile.family.isGeneric && reported.family.isGeneric { return }
        profile = reported
    }

    private mutating func handleRealtime(_ payload: [UInt8]) {
        guard let parsed = HuaweiHagridWspLib.parseRealtimeMeasurement(payload), parsed.weightKg > 0 else { return }
        out.liveKg = parsed.weightKg

        guard isScale3, !cycleCompleted else { return }
        pendingRealtime = parsed
        if publishPendingRealtime(), statusReady { finishCycle() }
    }

    private mutating func publishPendingRealtime() -> Bool {
        guard !published, let parsed = pendingRealtime else { return false }
        published = true

        publish(parsed, live: true)
        return true
    }

    private mutating func finishCycle() {
        guard !cycleCompleted else { return }
        cycleCompleted = true; statusReady = true; pendingRealtime = nil
        stopStatusPolling()
        startRearmPolling()
        if has(Chr.historyWeight) {
            historyCount = 0
            setTimer(.history, after: Self.historyDelay)
        }
    }

    private mutating func handleHistory(_ payload: [UInt8]) {
        guard let parsed = HuaweiHagridWspLib.parseHistoryMeasurement(payload), parsed.weightKg > 0 else { return }
        historyCount += 1
        let isNew = parsed.historyDedupeKey.map { publishedHistory.insert($0).inserted } ?? true
        if isNew { publish(parsed, live: false) }
        if parsed.isHistoryComplete != true, historyCount < Self.maxHistoryRecords {
            writePlain(Svc.bodyComposition, Chr.historyWeight, [0x00])
        }
    }

    private mutating func publish(_ parsed: HuaweiHagridWspLib.WeightMeasurement, live: Bool) {
        let user = context.user

        let scale3Ohm = parsed.lowFrequencyImpedance.first.flatMap { $0 > 0 ? Double($0) / 10 : nil }
        let low = isScale3 ? (scale3Ohm ?? parsed.representativeLowOhm) : parsed.representativeLowOhm
        let composition = isScale3
            ? HuaweiScale3BodyComposition.calculate(heightCm: user.heightCm, weightKg: parsed.weightKg, ageYears: user.age,
                                                    male: user.male, impedanceOhm: scale3Ohm ?? 0)
            : nil

        var m = ScaleMeasurement(weightKg: parsed.weightKg)
        m.timestamp = live ? nil : parsed.timestamp
        m.bodyFatPercent = composition?.bodyFatPercent ?? (parsed.fatPercent > 0 && parsed.fatPercent < 80 ? parsed.fatPercent : nil)
        m.waterPercent = composition?.waterPercent
        m.musclePercent = composition?.skeletalMusclePercent
        m.visceralFat = composition?.visceralFatLevel
        m.boneKg = composition?.boneMineralKg
        m.fatFreeMassKg = composition?.leanBodyMassKg
        m.basalMetabolismKcal = composition?.bmrKcal
        m.heartRate = parsed.heartRateBpm
        m.resistanceOhm = low
        out.measurements.append(m)
        if live { out.save[HuaweiKeys.lastWeightKg] = String(parsed.weightKg) }
    }

    private mutating func handleStandardWeight(_ payload: [UInt8]) {
        guard let parsed = HuaweiHagridWspLib.parseStandardWeight(payload), let weight = parsed.weightKg, weight > 0 else { return }
        var m = ScaleMeasurement(weightKg: weight)
        m.timestamp = parsed.timestamp
        out.measurements.append(m)
        if parsed.timestamp == nil { out.save[HuaweiKeys.lastWeightKg] = String(weight) }
    }

    private mutating func handleStandardBodyComposition(_ payload: [UInt8]) {
        guard let parsed = HuaweiHagridWspLib.parseStandardBodyComposition(payload), let weight = parsed.weightKg, weight > 0 else { return }
        var m = ScaleMeasurement(weightKg: weight)
        m.timestamp = parsed.timestamp
        m.bodyFatPercent = parsed.fatPercent.flatMap { $0 > 0 && $0 < 80 ? $0 : nil }
        m.musclePercent = parsed.musclePercent.flatMap { $0 > 0 && $0 < 100 ? $0 : nil }
        m.resistanceOhm = parsed.impedanceOhm.flatMap { $0 > 0 ? $0 : nil }
        out.measurements.append(m)
    }

    private mutating func handleStatus(_ payload: [UInt8]) {
        guard state == .ready else { return }
        let status = payload.first
        if cycleCompleted {
            if status == 0x01 { rearmCycle() }
            return
        }
        if status == 0x00 {
            statusReady = true
            guard isScale3 else {
                stopStatusPolling()
                sendPostMeasurementReads()
                return
            }
            if published || publishPendingRealtime() {
                finishCycle()
            } else {

                sendPostMeasurementReads()
            }
        } else if status == 0x01 {
            statusReady = false
        }
    }

    private mutating func startRearmPolling() {
        guard has(Chr.statusPoll) else { return }
        rearmActive = true
        writePlain(Svc.currentTime, Chr.statusPoll, [])
        setTimer(.rearm, after: Self.pollInterval)
    }

    private mutating func rearmCycle() {
        rearmActive = false
        if timer == .rearm || timer == .history { timer = nil }
        cycleCompleted = false; published = false; statusReady = false; postReadsStarted = false
        pendingRealtime = nil; historyCount = 0
        sendRealtimeRequest()
        startStatusPolling()
    }

    private mutating func startStatusPolling() {
        guard has(Chr.statusPoll) else {
            sendMeasurementDataRequests()
            return
        }
        pollingActive = true; statusReady = false; pollCount = 0
        sendStatusPoll()
        setTimer(.statusPoll, after: Self.pollInterval)
    }

    private mutating func stopStatusPolling() {
        pollingActive = false; pollCount = 0
        if timer == .statusPoll { timer = nil }
    }

    private mutating func sendStatusPoll() {
        pollCount += 1
        writePlain(Svc.currentTime, Chr.statusPoll, [])
    }

    private mutating func sendMeasurementDataRequests() {
        stopStatusPolling()
        guard state == .ready, !cycleCompleted else { return }
        sendPostMeasurementReads()
    }

    private mutating func sendPostMeasurementReads() {
        guard state == .ready, !cycleCompleted, !postReadsStarted else { return }
        postReadsStarted = true
        if isScale3 { sendRealtimeRequest() }
        if has(Chr.historyWeight) {
            historyCount = 0
            writePlain(Svc.bodyComposition, Chr.historyWeight, [])
        }
    }

    private mutating func sendRealtimeRequest() {
        guard state == .ready, !cycleCompleted else { return }
        writePlain(Svc.bodyComposition, Chr.realtimeWeight, [])
    }
}

public struct HuaweiScale3Driver: ScaleGattDriver {
    public let id = "huawei-scale-3"
    public var displayName: String { core.profile.displayName }
    var core = HuaweiHagridCore(marker: "HUAWEI SCALE 3")
    public init() {}
    public func matches(_ ad: ScaleAdvertisement) -> Bool { huaweiHagridFamily(ad) == .scale3 }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput { core.timerFired(context) }
}

public struct HuaweiScale3ProDriver: ScaleGattDriver {
    public let id = "huawei-scale-3-pro"
    public var displayName: String { core.profile.displayName }
    var core = HuaweiHagridCore(marker: "HUAWEI SCALE 3 PRO")
    public init() {}
    public func matches(_ ad: ScaleAdvertisement) -> Bool { huaweiHagridFamily(ad) == .scale3Pro }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput { core.timerFired(context) }
}

public struct HuaweiScale2ProDriver: ScaleGattDriver {
    public let id = "huawei-scale-2-pro"
    public var displayName: String { core.profile.displayName }
    var core = HuaweiHagridCore(marker: "HUAWEI SCALE 2 PRO")
    public init() {}
    public func matches(_ ad: ScaleAdvertisement) -> Bool { huaweiHagridFamily(ad) == .scale2Pro }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput { core.timerFired(context) }
}

public struct HonorScale2Driver: ScaleGattDriver {
    public let id = "honor-scale-2"
    public var displayName: String { core.profile.displayName }
    var core = HuaweiHagridCore(marker: "N001")
    public init() {}
    public func matches(_ ad: ScaleAdvertisement) -> Bool { huaweiHagridFamily(ad) == .honorScale2 }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput { core.timerFired(context) }
}

public struct HuaweiHagridGenericDriver: ScaleGattDriver {
    public let id = "huawei-hagrid-wsp"
    public var displayName: String { core.profile.displayName }
    var core = HuaweiHagridCore(marker: "DOBBY-B19")
    public init() {}
    public func matches(_ ad: ScaleAdvertisement) -> Bool { huaweiHagridFamily(ad) == .dobby }
    public mutating func connected(_ context: ScaleGattContext) -> ScaleGattOutput { core.connected(context) }
    public mutating func received(characteristic: String, bytes: [UInt8], _ context: ScaleGattContext) -> ScaleGattOutput {
        core.received(characteristic: characteristic, bytes: bytes, context)
    }
    public mutating func timerFired(_ context: ScaleGattContext) -> ScaleGattOutput { core.timerFired(context) }
}

private func huaweiHagridFamily(_ ad: ScaleAdvertisement) -> HuaweiHagridWspLib.Family? {
    HuaweiHagridCore.marker(in: ad).map { HuaweiHagridWspLib.productProfile(marker: $0).family }
}
