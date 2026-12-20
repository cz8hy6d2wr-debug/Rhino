import Foundation
import Combine
import WhoopStore
import StrandAnalytics
import OuraProtocol

@MainActor
final class SourceCoordinator: ObservableObject {

    private let registry: DeviceRegistry
    private let live: LiveState

    private let storeHandle: () async -> WhoopStore?

    private let startWhoop: () -> Void

    private let stopWhoop: () -> Void

    private let setWhoopPreferredPeripheral: (String?) -> Void

    private let setWhoopActiveDeviceId: (String) -> Void

    private let connectedPeripheralUUID: AnyPublisher<String?, Never>

    private let straplog: (String) -> Void

    private let ouraNightBand: () -> NightStandDown.Band?

    private var activeSource: (any LiveHRSource)?

    @Published private(set) var ouraSource: OuraLiveSource?

    private var pendingAdoptDeviceId: String?

    private var activeStrapId: String?

    private var onStrap = false

    private var activeWhoopId: String?

    private var connectedWhoopUuid: String?

    private var cancellables = Set<AnyCancellable>()

    init(registry: DeviceRegistry,
         live: LiveState,
         storeHandle: @escaping () async -> WhoopStore?,
         startWhoop: @escaping () -> Void,
         stopWhoop: @escaping () -> Void,
         setWhoopPreferredPeripheral: @escaping (String?) -> Void,
         setWhoopActiveDeviceId: @escaping (String) -> Void,
         connectedPeripheralUUID: AnyPublisher<String?, Never>,
         straplog: @escaping (String) -> Void = { _ in },
         ouraNightBand: @escaping () -> NightStandDown.Band? = { nil }) {
        self.registry = registry
        self.live = live
        self.storeHandle = storeHandle
        self.startWhoop = startWhoop
        self.stopWhoop = stopWhoop
        self.setWhoopPreferredPeripheral = setWhoopPreferredPeripheral
        self.setWhoopActiveDeviceId = setWhoopActiveDeviceId
        self.connectedPeripheralUUID = connectedPeripheralUUID
        self.straplog = straplog
        self.ouraNightBand = ouraNightBand
    }

    func start() {
        registry.$activeDeviceId
            .removeDuplicates()
            .sink { [weak self] id in self?.activeDeviceChanged(to: id) }
            .store(in: &cancellables)

        connectedPeripheralUUID
            .removeDuplicates()
            .sink { [weak self] uuid in self?.connectedPeripheralChanged(to: uuid) }
            .store(in: &cancellables)
    }

    func activeDeviceChanged(to id: String) {

        live.activeIsWhoop = isWhoop(id)

        if sourceKind(for: id) == .liveAppleWatch {
            switchToAppleWatch(id: id)
            return
        }

        if isWhoop(id) {
            switchToWhoop(id: id)
        } else {
            switchToStrap(id: id)
        }
    }

    private func switchToAppleWatch(id: String) {
        if onStrap {
            tearDownNonWhoopSource()
            activeStrapId = nil
            onStrap = false
        }

    }

    private func switchToWhoop(id: String) {

        if !onStrap, activeWhoopId == id, connectedWhoopUuid != nil { return }

        let peripheralId = peripheralId(for: id)

        if onStrap {

            tearDownNonWhoopSource()
            activeStrapId = nil
            onStrap = false
            pointWhoop(at: id, peripheralId: peripheralId)
            startWhoop()
        } else if activeWhoopId == nil {

            pointWhoop(at: id, peripheralId: peripheralId)
        } else if let peripheralId, peripheralId.caseInsensitiveCompare(connectedWhoopUuid ?? "") == .orderedSame {

            pointWhoop(at: id, peripheralId: peripheralId)
        } else {

            stopWhoop()
            pointWhoop(at: id, peripheralId: peripheralId)
            startWhoop()
        }
    }

    private func pointWhoop(at id: String, peripheralId: String?) {
        setWhoopPreferredPeripheral(peripheralId)
        setWhoopActiveDeviceId(id)
        activeWhoopId = id
    }

    private func switchToStrap(id: String) {

        if sourceKind(for: id) == .liveAppleWatch {
            switchToAppleWatch(id: id)
            return
        }

        guard activeStrapId != id else { return }

        if !onStrap { stopWhoop() }

        tearDownNonWhoopSource()

        let source = makeSource(for: id)

        if let pid = peripheralId(for: id), let uuid = UUID(uuidString: pid) {
            source.connect(uuid)
        } else {
            source.scan()
        }
        activeSource = source
        activeStrapId = id
        onStrap = true
    }

    private func makeSource(for id: String) -> any LiveHRSource {
        switch sourceKind(for: id) {
        case .ftms:  return makeFTMSSource(id: id)
        case .huami: return makeHuamiSource(id: id)
        case .oura:  return makeOuraSource(id: id)
        default:     return makeStandardSource(id: id)
        }
    }

    private func makeStandardSource(id: String) -> any LiveHRSource {
        StandardHRSource(
            live: live,
            deviceId: id,
            persist: { [storeHandle] streams in
                Task { if let store = await storeHandle() { _ = try? await store.insert(streams, deviceId: id) } }
            },
            log: straplog,

            onBattery: { [live] pct in live.setBattery(Double(pct)) },

            polarDebug: { UserDefaults.standard.bool(forKey: AppModel.polarDebugLoggingKey) })
    }

    private func makeFTMSSource(id: String) -> any LiveHRSource {
        FTMSSource(
            live: live,
            log: straplog,
            onBattery: { [live] pct in live.setBattery(Double(pct)) })
    }

    private func makeHuamiSource(id: String) -> any LiveHRSource {
        HuamiHRSource(
            live: live,
            deviceId: id,
            persist: { [storeHandle] streams in
                Task { if let store = await storeHandle() { _ = try? await store.insert(streams, deviceId: id) } }
            },
            log: straplog,
            onBattery: { [live] pct in live.setBattery(Double(pct)) })
    }

    private static func dupGenShape(_ s: CachedSleepSession) -> String {
        let json = s.stagesJSON ?? ""
        let segments = json.components(separatedBy: "\"stage\"").count - 1
        return "[\(s.startTs) -> \(s.endTs)] min=\((s.endTs - s.startTs) / 60) segs=\(segments) json=\(json.utf8.count)"
    }

    private func makeOuraSource(id: String) -> any LiveHRSource {
        let ringGen = OuraRingGen.from(model: model(for: id) ?? "")

        let adoptIntent = (pendingAdoptDeviceId == id)
        pendingAdoptDeviceId = nil
        let source = OuraLiveSource(
            live: live,
            deviceId: id,
            ringGen: ringGen,
            authKey: { OuraKeyStore.read(deviceId: id) },
            persist: { [storeHandle] streams in
                Task { if let store = await storeHandle() { _ = try? await store.insert(streams, deviceId: id) } }
            },
            persistSleepSession: { [storeHandle, straplog] session in

                Task {
                    guard let store = await storeHandle() else { return }

                    let from = session.startTs - 16 * 3600 - 3600
                    let to = session.endTs + 3600

                    let stored = (try? await store.sleepSessions(deviceId: id, from: from, to: to, limit: 64)) ?? []
                    for e in stored where e.startTs != session.startTs && SleepSessionDedup.isDuplicate(session, e) {
                        straplog("Oura: dup-gen(#1284) persist \(SourceCoordinator.dupGenShape(session)) duplicates stored \(SourceCoordinator.dupGenShape(e)) startDelta=\(session.startTs - e.startTs)s (end-anchor drift) - cross-connection DB read")
                    }
                    if UserDefaults.standard.bool(forKey: AppModel.ouraOnsetKeyingKey) {

                        let plan = SleepSessionDedup.planBank(candidate: session, existing: stored)
                        if plan.bank {

                            do {
                                try await store.upsertSleepSessions([session], deviceId: id)
                                for s in plan.supersededStarts {
                                    _ = try? await store.deleteSleepSession(deviceId: id, startTs: s)
                                }
                                straplog("Oura: onset-key(#1284) banked \(SourceCoordinator.dupGenShape(session)) superseded \(plan.supersededStarts.count) stored row(s) - generation keying")
                            } catch {
                                straplog("Oura: onset-key(#1284) bank FAILED (\(error.localizedDescription)) - kept \(stored.count) stored row(s); heal will reconcile")
                            }
                        } else {
                            straplog("Oura: onset-key(#1284) suppressed \(SourceCoordinator.dupGenShape(session)) - a stored same-night row is at least as complete")
                        }
                    } else {
                        _ = try? await store.upsertSleepSessions([session], deviceId: id)
                    }
                }
            },
            allDayLiveHR: { UserDefaults.standard.bool(forKey: AppModel.ouraAllDayLiveHRKey) },
            nightBand: ouraNightBand,
            log: straplog,
            onBattery: { [live] pct in live.setBattery(Double(pct)) },
            onModel: { [registry] model in registry.setModel(id, model: model) },
            onSerial: { [weak self] serial in self?.adoptOuraSerial(currentId: id, serial: serial) },
            onsetKeying: { UserDefaults.standard.bool(forKey: AppModel.ouraOnsetKeyingKey) },
            notifyMaskFull: { UserDefaults.standard.bool(forKey: AppModel.ouraNotifyMaskFullKey) },
            adoptIntent: adoptIntent)
        if adoptIntent { straplog("Oura: adopt consent granted - this session may install NOOP's key") }
        ouraSource = source
        return source
    }

    private func adoptOuraSerial(currentId: String, serial: String) {
        let serialId = "\(ExperimentalBrand.oura.idPrefix)-\(serial)"
        guard currentId != serialId, registry.activeDeviceId == currentId else { return }
        Task { @MainActor [weak self] in
            guard let self, self.registry.activeDeviceId == currentId else { return }
            if self.registry.adoptSerialIdentity(from: currentId, to: serialId) {

                if let key = OuraKeyStore.read(deviceId: currentId) {
                    _ = OuraKeyStore.save(key, deviceId: serialId)
                    OuraKeyStore.clear(deviceId: currentId)
                }
                self.straplog("Oura: adopted stable serial id \(serialId) (was \(currentId)) - re-pointing onto the ring's serial (#771)")
                self.registry.setActive(serialId)
            }
        }
    }

    func requestOuraAdopt(deviceId: String) {
        pendingAdoptDeviceId = deviceId
    }

    func reconnectActiveRing() {
        ouraSource?.reconnect()
    }

    private func tearDownNonWhoopSource() {
        activeSource?.stop()
        activeSource = nil
        ouraSource = nil
    }

    private func touchLastSeen(forStrap uuid: String) {
        guard let device = registry.device(forPeripheralId: uuid) else { return }
        registry.touchLastSeen(device.id)
    }

    private func connectedPeripheralChanged(to uuid: String?) {

        let previouslyConnectedTo = connectedWhoopUuid
        connectedWhoopUuid = uuid
        guard let uuid else {

            if let previouslyConnectedTo { touchLastSeen(forStrap: previouslyConnectedTo) }
            return
        }

        let activeId = registry.activeDeviceId
        guard isWhoop(activeId),
              let device = registry.devices.first(where: { $0.id == activeId }) else { return }

        switch device.peripheralId {
        case .none:

            registry.setPeripheralId(activeId, peripheralId: uuid)
            registry.touchLastSeen(activeId)
        case .some(uuid):
            registry.touchLastSeen(activeId)
        case .some(let existing):

            if live.encryptedBond {
                live.append(log: "Multi-WHOOP (#52): active device \(activeId) was pinned to strap \(existing) which refused to bond — re-adopting the working strap \(uuid).")
                registry.setPeripheralId(activeId, peripheralId: uuid)
                registry.touchLastSeen(activeId)
            } else {
                live.append(log: "Multi-WHOOP: active device \(activeId) is registered to strap \(existing) but \(uuid) connected — not overwriting.")
            }
        }
    }

    private func peripheralId(for id: String) -> String? {
        registry.devices.first(where: { $0.id == id })?.peripheralId
    }

    private func sourceKind(for id: String) -> SourceKind? {
        registry.devices.first(where: { $0.id == id })?.sourceKind
    }

    private func model(for id: String) -> String? {
        registry.devices.first(where: { $0.id == id })?.model
    }

    private func isWhoop(_ id: String) -> Bool {
        if id == "my-whoop" { return true }
        guard let device = registry.devices.first(where: { $0.id == id }) else { return true }
        return Self.isWhoop(device)
    }

    static func isWhoop(_ device: PairedDevice) -> Bool { SourceIdentity.isWhoop(device) }
}
