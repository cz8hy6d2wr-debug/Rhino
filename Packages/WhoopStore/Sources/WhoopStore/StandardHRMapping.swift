import Foundation
import WhoopProtocol

public enum StandardHRMapping {

    public static let contactEventKind = "STANDARD_HR_CONTACT"

    public static func shouldRecordContact(previous: StandardHRContact?,
                                           current: StandardHRContact) -> Bool {
        previous != current
    }

    public static func samples(fromHR hr: Int, rr: [Int], contact: StandardHRContact? = nil,
                               at ts: Int) -> Streams {
        let events = contact.map { [
            WhoopEvent(ts: ts, kind: contactEventKind, payload: ["contact": .string($0.rawValue)])
        ] } ?? []
        return Streams(
            hr: [HRSample(ts: ts, bpm: hr)],
            rr: rr.map { RRInterval(ts: ts, rrMs: $0) },
            events: events
        )
    }

    public static func contactSample(ts: Int, payloadJSON: String) throws -> StandardHRContactSample {
        let payload = try JSONDecoder().decode([String: ParsedValue].self, from: Data(payloadJSON.utf8))
        guard case let .string(raw)? = payload["contact"] else {
            throw ContactSampleError.missingContact
        }
        guard let contact = StandardHRContact(rawValue: raw) else {
            throw ContactSampleError.unknownContact(raw)
        }
        return StandardHRContactSample(ts: ts, contact: contact)
    }

    public enum ContactSampleError: Error, Equatable {
        case missingContact
        case unknownContact(String)
    }
}

public struct StandardHRContactSample: Equatable, Sendable {
    public let ts: Int
    public let contact: StandardHRContact
    public init(ts: Int, contact: StandardHRContact) {
        self.ts = ts
        self.contact = contact
    }
}
