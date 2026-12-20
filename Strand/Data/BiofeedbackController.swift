import Foundation
import Combine
import SwiftUI
import StrandAnalytics

@MainActor
final class BiofeedbackController: ObservableObject {

    enum SessionKind: Equatable {
        case none

        case resonanceSweep(bpm: Double, paceIndex: Int, paceCount: Int)

        case resonanceSession(bpm: Double)

        case calmMe

        case protocolSession(id: String)
    }

    @Published private(set) var session: SessionKind = .none

    @Published private(set) var running = false

    @Published private(set) var phase: BreathPhase = .inhale

    @Published private(set) var elapsedSeconds: Int = 0

    @Published private(set) var sweepLabel: String? = nil

    @Published private(set) var sweepProgress: Double = 0

    @Published private(set) var lastSweep: ResonanceEngine.SweepResult? = nil

    private unowned let model: AppModel
    private let live: LiveState

    private var bondWatch: AnyCancellable?

    init(model: AppModel, live: LiveState) {
        self.model = model
        self.live = live

        bondWatch = live.$bonded
            .removeDuplicates()
            .sink { [weak self] isBonded in
                guard let self, !isBonded, self.running else { return }
                self.stop()
            }
    }

    private var pending: [DispatchWorkItem] = []
    private var secondTimer: AnyCancellable?

    private var calmTick: DispatchWorkItem?

    private var sweepRRSub: AnyCancellable?

    var canBuzz: Bool { live.bonded && live.encryptedBond }

    private func fireBuzz(loops: Int) {

        guard loops > 0, canBuzz else { return }

        model.buzz(loops: UInt8(clamping: loops), gate: HapticPrefs.breathing)
    }

    private func startSecondTimer() {
        elapsedSeconds = 0
        secondTimer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.elapsedSeconds += 1 }
    }

    private func clearSchedule() {
        pending.forEach { $0.cancel() }
        pending.removeAll()
        calmTick?.cancel()
        calmTick = nil
        secondTimer?.cancel()
        secondTimer = nil
        sweepRRSub?.cancel()
        sweepRRSub = nil
    }

    func stop() {
        clearSchedule()
        model.stopHaptics()
        ScreenIdle.keepAwake(false)
        running = false
        session = .none
        sweepLabel = nil
        phase = .inhale
    }

    func startResonanceSession(bpm: Double, cycles: Int) {
        stop()
        session = .resonanceSession(bpm: bpm)
        running = true
        ScreenIdle.keepAwake(true)
        startSecondTimer()
        walkCues(
            BreathPacer.schedule(bpm: bpm, cycles: cycles),
            completionAfterMs: BreathPacer.sessionDurationMs(bpm: bpm, cycles: cycles)
        ) { [weak self] in
            self?.stop()
        }
    }

    func startProtocolSession(_ proto: BreathProtocol, sessionMs: Int) {
        stop()
        session = .protocolSession(id: proto.id)
        running = true
        ScreenIdle.keepAwake(true)
        startSecondTimer()
        walkCues(
            BreathProtocolPlayer.schedule(proto, sessionMs: sessionMs),
            completionAfterMs: sessionMs
        ) { [weak self] in
            self?.stop()
        }
    }

    private func walkCues(
        _ cues: [BreathCue],
        completionAfterMs: Int,
        onComplete: @escaping () -> Void
    ) {
        let duration = max(0, completionAfterMs)
        guard duration > 0 else { onComplete(); return }
        for cue in cues where cue.offsetMs < duration {
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.phase = cue.phase
                self.fireBuzz(loops: cue.loops)
            }
            pending.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(cue.offsetMs), execute: item)
        }
        let endItem = DispatchWorkItem { onComplete() }
        pending.append(endItem)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(duration), execute: endItem)
    }

    func startSweep(quick: Bool, secondsPerPace: Int = 120, paces custom: [Double]? = nil) {
        stop()
        let paces = custom ?? (quick ? ResonanceEngine.quickSweepPaces : ResonanceEngine.fullSweepPaces)
        running = true
        ScreenIdle.keepAwake(true)
        startSecondTimer()
        sweepProgress = 0
        lastSweep = nil
        sweepSamples = []

        func runPace(_ index: Int) {
            guard index < paces.count, running else {
                sweepRRSub?.cancel()
                sweepRRSub = nil
                finishSweep(sweepSamples)
                return
            }
            let bpm = paces[index]
            session = .resonanceSweep(bpm: bpm, paceIndex: index, paceCount: paces.count)
            sweepLabel = String(localized: "Testing \(String(format: "%.1f", bpm)) br/min…")

            let startTs = Int(Date().timeIntervalSince1970)
            var bucket: [ResonanceEngine.RrBeat] = []
            sweepRRSub?.cancel()
            sweepRRSub = live.$rr.sink { rr in
                let now = Int(Date().timeIntervalSince1970)
                for ms in rr where ms > 300 && ms < 2000 {
                    bucket.append(ResonanceEngine.RrBeat(ts: now, rrMs: ms))
                }
            }

            let cycles = max(1, Int((Double(secondsPerPace) * bpm / 60.0).rounded()))
            walkCues(
                BreathPacer.schedule(bpm: bpm, cycles: cycles),
                completionAfterMs: secondsPerPace * 1_000
            ) { [weak self] in
                guard let self else { return }
                let endTs = Int(Date().timeIntervalSince1970)
                self.sweepSamples.append(ResonanceEngine.PaceSample(bpm: bpm, rr: bucket,
                                                                    startTs: startTs, endTs: endTs))
                self.sweepProgress = Double(index + 1) / Double(paces.count)
                runPace(index + 1)
            }
        }

        runPace(0)
    }

    private var sweepSamples: [ResonanceEngine.PaceSample] = []

    func keepSweep() {
        guard running, case .resonanceSweep = session else { return }
        finishSweep(sweepSamples)
    }

    private func finishSweep(_ samples: [ResonanceEngine.PaceSample]) {
        let result = ResonanceEngine.sweep(samples)
        lastSweep = result
        sweepSamples = []

        if result.didLock {
            BiofeedbackPrefs.saveLockedPace(result.lockedBpm, date: Date())
        }
        stop()
    }

}
