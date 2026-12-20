import Foundation
import Combine
import WhoopStore

@MainActor
final class DeviceRegistry: ObservableObject {

    @Published private(set) var devices: [PairedDevice] = []

    @Published private(set) var activeDeviceId: String = "my-whoop"

    private let store: DeviceRegistryStore

    init(store: DeviceRegistryStore) {
        self.store = store
    }

    func reload() {
        guard let rows = try? store.all() else { return }
        devices = rows
        if let active = rows.first(where: { $0.status == .active })?.id {
            activeDeviceId = active
        }
    }

    func add(_ device: PairedDevice) {
        try? store.add(device)
        reload()
    }

    func setActive(_ id: String) {
        try? store.setActive(id)
        reload()
    }

    @discardableResult
    func adoptSerialIdentity(from activeId: String, to serialId: String) -> Bool {
        let moved = (try? store.adoptSerialIdentity(from: activeId, to: serialId)) ?? false
        if moved { reload() }
        return moved
    }

    @discardableResult
    func reclaimLegacyWhoop() -> Bool {
        let folded = (try? store.reclaimLegacyWhoop()) ?? false
        if folded { reload() }
        return folded
    }

    func archive(_ id: String) {
        try? store.archive(id)
        reload()
    }

    func rename(_ id: String, to name: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        try? store.rename(id, nickname: (trimmed?.isEmpty == false) ? trimmed : nil)
        reload()
    }

    func deleteDeviceData(_ id: String, store: WhoopStore) async {
        guard ImuSessionFileStore.shared.deleteDevice(id) else { return }
        do {
            try await store.deleteAllData(deviceId: id)
        } catch {
            return
        }
        IntelligenceEngine.forgetAnalyzeWatermark()
        reload()
    }

    func forget(_ id: String, store: WhoopStore) async {
        guard ImuSessionFileStore.shared.deleteDevice(id) else { return }
        do {
            try await store.deleteAllData(deviceId: id)
        } catch {
            return
        }
        IntelligenceEngine.forgetAnalyzeWatermark()
        try? self.store.remove(id)
        reload()
    }

    func setPeripheralId(_ id: String, peripheralId: String?) {
        try? store.setPeripheralId(id, peripheralId: peripheralId)
        reload()
    }

    func touchLastSeen(_ id: String, at ts: Int = Int(Date().timeIntervalSince1970)) {
        try? store.touchLastSeen(id, at: ts)
        reload()
    }

    func device(forPeripheralId peripheralId: String) -> PairedDevice? {
        (try? store.device(forPeripheralId: peripheralId)) ?? nil
    }

    func setModel(_ id: String, model: String) {
        try? store.setModel(id, model: model)
        reload()
    }
}
