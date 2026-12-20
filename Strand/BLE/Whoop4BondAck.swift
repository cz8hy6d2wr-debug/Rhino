import Foundation

enum Whoop4BondAck: Equatable {

    case firstBond

    case reprove

    case alreadyProven

    static func classify(didBond: Bool, encryptedBond: Bool, samePeripheralAsBond: Bool) -> Whoop4BondAck {
        if !didBond { return .firstBond }
        if !samePeripheralAsBond { return .firstBond }
        return encryptedBond ? .alreadyProven : .reprove
    }
}
