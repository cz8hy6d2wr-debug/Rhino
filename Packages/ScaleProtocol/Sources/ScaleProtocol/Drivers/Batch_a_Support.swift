import Foundation

extension ScaleAdvertisement {

    private static func batchAShort(_ uuid: String) -> String {
        let u = uuid.uppercased()
        if u.count == 36, u.hasPrefix("0000"), u.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            return String(u.dropFirst(4).prefix(4))
        }
        return u
    }

    func batchAAdvertises(service short: String) -> Bool {
        serviceUUIDs.contains { Self.batchAShort($0) == short }
    }

    func batchAServiceData(_ short: String) -> [UInt8]? {
        serviceData.first { Self.batchAShort($0.key) == short }?.value
    }

    var batchASortedRecords: [(key: UInt16, value: [UInt8])] {
        manufacturerData.sorted { $0.key < $1.key }.map { (key: $0.key, value: $0.value) }
    }
}
