import Foundation
import WhoopStore

enum StepsSource: String, CaseIterable {
    case automatic, strap, phone

    static let key = "steps.source"

    static var current: StepsSource {
        StepsSource(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .automatic
    }

    var title: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .strap: String(localized: "Strap")
        case .phone: String(localized: "Phone")
        }
    }

    var detail: String {
        switch self {
        case .automatic: String(localized: "Your strap's count, and your phone's on a day the strap missed.")
        case .strap: String(localized: "Your strap's count only. A day it missed shows no steps.")
        case .phone: String(localized: "Apple Health's count only, if your strap counts arm movement as steps.")
        }
    }

    func detail(other: String?) -> String {
        guard let other else { return detail }
        switch self {
        case .automatic: return String(localized: "The count from your day's device, your strap or \(other). On a day neither counted, your phone's.")
        case .strap: return String(localized: "The count from your day's device, your strap or \(other). Never your phone's.")
        case .phone: return String(localized: "Apple Health's count, leaving out \(other), if your strap counts arm movement as steps.")
        }
    }

    nonisolated static func apply(_ source: StepsSource, to days: [DailyMetric], phone: [DailyMetric]) -> [DailyMetric] {
        let phoneSteps = Dictionary(phone.compactMap { d in d.steps.flatMap { $0 > 0 ? (d.day, $0) : nil } },
                                    uniquingKeysWith: { _, last in last })
        switch source {
        case .strap:
            return days
        case .automatic:
            return days.map { d in (d.steps ?? 0) > 0 ? d : (phoneSteps[d.day].map(d.withSteps) ?? d) }
        case .phone:
            return days.map { $0.withSteps(phoneSteps[$0.day]) }
        }
    }
}
