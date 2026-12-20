import Foundation

enum GattCapability {

    private static let broadcast: UInt = 0x01
    private static let read: UInt = 0x02
    private static let writeNoResponse: UInt = 0x04
    private static let write: UInt = 0x08
    private static let notify: UInt = 0x10
    private static let indicate: UInt = 0x20
    private static let signedWrite: UInt = 0x40
    private static let extended: UInt = 0x80

    static func propertyNames(_ properties: UInt) -> String {
        var names: [String] = []
        if properties & broadcast != 0 { names.append("Broadcast") }
        if properties & read != 0 { names.append("Read") }
        if properties & writeNoResponse != 0 { names.append("WriteNoResponse") }
        if properties & write != 0 { names.append("Write") }
        if properties & notify != 0 { names.append("Notify") }
        if properties & indicate != 0 { names.append("Indicate") }
        if properties & signedWrite != 0 { names.append("SignedWrite") }
        if properties & extended != 0 { names.append("Extended") }
        return names.isEmpty ? "none" : names.joined(separator: "+")
    }

    static func treeLines(_ services: [(String, [(String, UInt)])]) -> [String] {
        if services.isEmpty { return ["GATT tree: no services discovered"] }
        var out = ["GATT tree: \(services.count) service(s)"]
        for (svc, chars) in services {
            out.append("  service \(svc) (\(chars.count) char)")
            for (uuid, props) in chars {
                out.append("    \(uuid) props=0x\(String(props, radix: 16)) (\(propertyNames(props)))")
            }
        }
        return out
    }
}
