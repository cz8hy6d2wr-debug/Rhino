import Combine
import SwiftUI

@MainActor
final class NoopLiveGlance: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var bonded = false

    @Published private(set) var fitbitLive = false

    var showsHeartRate: Bool { connected || fitbitLive }

    let heart = NoopLiveHeart()

    var heartRate: Int? { heart.bpm }

    @Published private(set) var batteryPercent: Int?

    @Published private(set) var syncing = false

    @Published private(set) var charging = false

    private var latestHeartRate: Int?
    private var bound: ObjectIdentifier?
    private var subscriptions: Set<AnyCancellable> = []

    func bind(to live: LiveState) {
        let id = ObjectIdentifier(live)
        guard bound != id else { return }
        bound = id
        subscriptions.removeAll()

        connected = live.connected
        bonded = live.bonded
        heart.bpm = live.heartRate
        latestHeartRate = live.heartRate
        batteryPercent = live.batteryPct.map { Int($0.rounded()) }
        syncing = live.backfilling
        charging = live.charging == true

        live.$connected.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.connected = $0 }.store(in: &subscriptions)
        live.$bonded.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.bonded = $0 }.store(in: &subscriptions)
        FitbitLiveLink.shared.$streaming.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.fitbitLive = $0 }.store(in: &subscriptions)

        live.$heartRate.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.latestHeartRate = $0
                if UIApplication.shared.applicationState == .active { self?.heart.bpm = $0 }
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self, self.heart.bpm != self.latestHeartRate else { return }
                self.heart.bpm = self.latestHeartRate
            }.store(in: &subscriptions)
        live.$batteryPct.map { $0.map { Int($0.rounded()) } }.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.batteryPercent = $0 }.store(in: &subscriptions)
        live.$backfilling.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncing = $0 }.store(in: &subscriptions)
        live.$charging.map { $0 == true }.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.charging = $0 }.store(in: &subscriptions)
    }
}

enum StrapStatus: Equatable {
    case offline

    case connecting

    case liveHeartRateOnly
    case ready
    case syncing
    case needsYou(StrapProblem)

    @MainActor init(_ live: LiveState) {
        #if DEBUG

        if CommandLine.arguments.contains("--noop-strap-held") { self = .needsYou(.historyHeld); return }
        #endif
        self = Self.resolve(connected: live.connected, bonded: live.bonded, encryptedBond: live.encryptedBond,
                            backfilling: live.backfilling, pairingHint: live.pairingHint,
                            reconnectGuide: live.reconnectGuide, needsReboot: live.strapNeedsReboot,
                            historyHeld: StrapHistoryHold.isHeld(historyEmpty: live.historySyncExperimental,
                                                                 firmware: live.strapFirmware,
                                                                 lockStatus: live.strapLockStatus))
    }

    static func resolve(connected: Bool, bonded: Bool, encryptedBond: Bool, backfilling: Bool,
                        pairingHint: String?, reconnectGuide: String?, needsReboot: Bool,
                        historyHeld: Bool = false) -> StrapStatus {
        if reconnectGuide != nil { return .needsYou(.pairingReset) }
        if let hint = pairingHint { return .needsYou(StrapProblem(pairingHint: hint)) }
        if connected && needsReboot { return .needsYou(.behind) }
        guard connected else { return .offline }
        if historyHeld { return .needsYou(.historyHeld) }
        if backfilling { return .syncing }
        guard bonded else { return .connecting }
        return encryptedBond ? .ready : .liveHeartRateOnly
    }

    var title: String {
        switch self {
        case .offline: String(localized: "Disconnected")
        case .connecting: String(localized: "Connecting…")
        case .liveHeartRateOnly: String(localized: "Live heart rate only")
        case .ready: String(localized: "Connected and reading")
        case .syncing: String(localized: "Syncing history")
        case .needsYou(let problem): problem.title
        }
    }

    var isLinked: Bool {
        switch self {
        case .offline: false
        case .needsYou(let problem): problem == .behind || problem == .handshakeOff || problem == .historyHeld
        default: true
        }
    }
}

enum StrapProblem: Equatable {

    case refusesToPair

    case pairingPaused

    case handshakeOff

    case handshakeUnanswered

    case pairingReset

    case behind

    case historyHeld

    init(pairingHint hint: String) {
        switch hint {
        case BondRefusalGiveUp.helloSuppressedHint(): self = .handshakeOff
        case BondRefusalGiveUp.pausedHintHandshakeUnanswered(): self = .handshakeUnanswered
        case BondRefusalGiveUp.pausedHint(): self = .pairingPaused
        default: self = .refusesToPair
        }
    }

    var title: String {
        switch self {
        case .refusesToPair: String(localized: "Your strap won't pair")
        case .pairingPaused: String(localized: "Aura stopped trying to pair")
        case .handshakeOff: String(localized: "Live heart rate only")
        case .handshakeUnanswered: String(localized: "Your strap doesn't answer")
        case .pairingReset: String(localized: "Pair your strap again")
        case .behind: String(localized: "Strap data is stuck")
        case .historyHeld: String(localized: "Strap is holding its history")
        }
    }

    var detail: String {
        switch self {
        case .refusesToPair, .pairingPaused:
            String(localized: "The WHOOP app may still hold it, or this iPhone has an old pairing. Close the WHOOP app. Tap the strap until its lights flash blue. If it is listed in Settings › Bluetooth, choose Forget This Device. Then tap Connect.")
        case .handshakeOff:
            String(localized: "The secure link never completes, so Aura keeps only heart rate. History, motion, skin temperature, SpO₂ and breathing wait until it pairs. Tap the strap until its lights flash blue, then tap Connect.")
        case .handshakeUnanswered:
            String(localized: "The secure link never completes and drops after a few seconds, so Aura stopped retrying to save both batteries. Tap Connect to try again. If it keeps happening, share your strap log.")
        case .pairingReset:
            String(localized: "A WHOOP update or the WHOOP app reset its pairing. Close the WHOOP app. Forget the strap in Settings › Bluetooth. Tap the strap until its lights flash blue, then tap Connect.")
        case .behind:
            String(localized: "Your strap holds newer data that isn't coming across. Aura is trying to recover it. If it lasts, restarting the strap usually clears it.")
        case .historyHeld:
            String(localized: "This strap's firmware keeps its stored history until a WHOOP membership renews it. Your data in Aura is safe. Charging or pairing again won't change this. Live heart rate still records while the strap stays connected, and Aura builds your sleep from it, less exactly.")
        }
    }
}

@MainActor
final class NoopLiveHeart: ObservableObject {
    @Published fileprivate(set) var bpm: Int?
}

struct NoopLiveBPMReader<Content: View>: View {
    var off = false
    @ViewBuilder let content: (Int?) -> Content
    @EnvironmentObject private var glance: NoopLiveGlance

    var body: some View {
        Reading(glance: glance, heart: glance.heart, off: off, content: content)
    }

    private struct Reading: View {
        @ObservedObject var glance: NoopLiveGlance
        @ObservedObject var heart: NoopLiveHeart
        let off: Bool
        let content: (Int?) -> Content

        var body: some View { content(off || !glance.showsHeartRate ? nil : heart.bpm) }
    }
}
