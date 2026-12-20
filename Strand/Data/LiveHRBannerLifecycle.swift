import Foundation

enum LiveHRBannerLifecycle {

    enum Step: Equatable { case nothing, start, push, renew, end }

    static let renewAfter: TimeInterval = 60 * 60

    static func step(switchOn: Bool, standsAside: Bool, linkUp: Bool, showing: Bool, age: TimeInterval?,
                     appActive: Bool) -> Step {
        guard switchOn, !standsAside else { return showing ? .end : .nothing }
        if showing { return appActive && (age ?? .infinity) >= renewAfter ? .renew : .push }
        return linkUp && appActive ? .start : .nothing
    }

    enum Listed: Equatable { case showing, ended, gone }

    static func removes(_ banner: Listed, besideFresh: Bool) -> Bool {
        switch banner {
        case .ended: return true
        case .showing: return besideFresh
        case .gone: return false
        }
    }
}
