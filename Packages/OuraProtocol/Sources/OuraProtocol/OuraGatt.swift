import Foundation

public enum OuraGatt {

    public static let serviceUUID = "98ED0001-A541-11E4-B6A0-0002A5D5C51B"

    public static let writeCharacteristicUUID = "98ED0002-A541-11E4-B6A0-0002A5D5C51B"

    public static let notifyCharacteristicUUID = "98ED0003-A541-11E4-B6A0-0002A5D5C51B"

    public static let extraCharacteristic4UUID = "98ED0004-A541-11E4-B6A0-0002A5D5C51B"
    public static let extraCharacteristic5UUID = "98ED0005-A541-11E4-B6A0-0002A5D5C51B"
    public static let extraCharacteristic6UUID = "98ED0006-A541-11E4-B6A0-0002A5D5C51B"

    public static let mtuGen3 = 203
    public static let mtuGen45 = 247

    public static let attOverhead = 3

    public static func characteristicUUIDs(for gen: OuraRingGen) -> [String] {
        switch gen {
        case .gen3, .gen4:
            return [writeCharacteristicUUID, notifyCharacteristicUUID]
        case .gen5:
            return [writeCharacteristicUUID, notifyCharacteristicUUID,
                    extraCharacteristic4UUID, extraCharacteristic5UUID, extraCharacteristic6UUID]
        }
    }
}
