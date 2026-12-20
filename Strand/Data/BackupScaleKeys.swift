import Foundation
import Security

enum BackupScaleKeys {
    static let entryName = "scale-keys.plist"
    static let optInKey = "backup.includeScaleKeys"
    static let maxBytes: Int64 = 64 * 1024

    private static let bindKeyService = "noop.scale.s400"
    private static let driverPrefix = "noop.scale.driver."

    static var included: Bool {
        get { UserDefaults.standard.object(forKey: optInKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: optInKey) }
    }

    static func isScaleService(_ service: String) -> Bool {
        service == bindKeyService || service.hasPrefix(driverPrefix)
    }

    static func encode() -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecReturnAttributes as String: true,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitAll]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return nil }
        var values: [String: Data] = [:]
        for item in items {
            guard let service = item[kSecAttrService as String] as? String, isScaleService(service),
                  let data = item[kSecValueData as String] as? Data else { continue }
            values[service] = data
        }
        guard !values.isEmpty else { return nil }
        return try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }

    static func apply(_ data: Data) {
        guard let values = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Data] else { return }
        for (service, value) in values where isScaleService(service) {
            SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
            let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                       kSecAttrService as String: service,
                                       kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                       kSecValueData as String: value]
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}
