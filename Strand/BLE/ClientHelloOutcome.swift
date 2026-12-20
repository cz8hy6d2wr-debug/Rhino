import Foundation

enum ClientHelloOutcome {
    static func line(isHelloChar: Bool, charUuid: String?, elapsedMs: Int, status: String?) -> String {
        guard let charUuid else {
            return "CLIENT_HELLO outcome: NO write callback after \(elapsedMs)ms — the link dropped before"
                + " the stack reported, so the strap may never have seen it"
        }
        let where_ = charUuid.trimmingCharacters(in: .whitespaces).isEmpty ? "unknown" : charUuid
        let st = (status?.trimmingCharacters(in: .whitespaces).isEmpty == false) ? " \(status!)" : ""
        if isHelloChar {
            return "CLIENT_HELLO outcome: acked by \(where_) after \(elapsedMs)ms\(st)"
        }
        return "CLIENT_HELLO outcome: bond declared from a DIFFERENT characteristic \(where_) after"
            + " \(elapsedMs)ms\(st) — this is NOT a CLIENT_HELLO ack (#1635)"
    }

    enum HelloAck: Equatable {

        case firstBond

        case reprove

        case alreadyProven

        case notAnAck
    }

    static func classify(
        isHelloChar: Bool,
        helloOutstanding: Bool,
        alreadyBonded: Bool,
        encryptedBond: Bool,
        samePeripheralAsBond: Bool,
        isWhoop5: Bool
    ) -> HelloAck {
        guard isWhoop5, isHelloChar, helloOutstanding else { return .notAnAck }
        if !alreadyBonded { return .firstBond }
        if !samePeripheralAsBond { return .firstBond }
        return encryptedBond ? .alreadyProven : .reprove
    }

    static func isAck(
        isHelloChar: Bool,
        helloOutstanding: Bool,
        alreadyBonded: Bool,
        isWhoop5: Bool
    ) -> Bool {
        classify(isHelloChar: isHelloChar,
                 helloOutstanding: helloOutstanding,
                 alreadyBonded: alreadyBonded,
                 encryptedBond: false,
                 samePeripheralAsBond: true,
                 isWhoop5: isWhoop5) == .firstBond
    }

    static func declinedLine(charUuid: String?, status: String?) -> String {
        let uuid = charUuid?.trimmingCharacters(in: .whitespaces) ?? ""
        let whereFrom = uuid.isEmpty ? "unknown" : uuid
        let trimmedStatus = status?.trimmingCharacters(in: .whitespaces) ?? ""
        let st = trimmedStatus.isEmpty ? "" : " \(trimmedStatus)"
        return "CLIENT_HELLO outcome: completion from \(whereFrom)\(st) with NO hello outstanding — not a bond,"
            + " so the link stays unbonded (#1635)"
    }

    static let minPlausibleAttRoundTripMs = 8

    static func unverifiedBondTimingLine(elapsedMs: Int) -> String? {
        guard elapsedMs < minPlausibleAttRoundTripMs else { return nil }
        return "CLIENT_HELLO outcome: acked after \(elapsedMs)ms — under one BLE connection interval,"
            + " so the callback most likely came from the local stack rather than the strap. CoreBluetooth"
            + " exposes no link-encryption state, so the bond is UNVERIFIED on this platform (#1883, #1635)."
            + " The handshake proceeds because there is no alternative source of truth on Apple."
    }
}

