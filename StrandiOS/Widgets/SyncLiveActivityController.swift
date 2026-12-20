#if os(iOS)
import ActivityKit
import Combine
import Foundation
import UIKit

@MainActor
final class SyncLiveActivityController {
    static let shared = SyncLiveActivityController()

    private var activity: Activity<SyncActivityAttributes>?
    private var cancellables: Set<AnyCancellable> = []

    private weak var live: LiveState?
    private var startedAt = Date()
    private var lastPush: Date = .distantPast
    private var lastPushedChunks = -1
    private let authInfo = ActivityAuthorizationInfo()
    private var isStarting = false

    private static let staleAfter: TimeInterval = 600

    private static let finalShownFor: TimeInterval = 8
    private static let chunkMinInterval: TimeInterval = 2

    var holdsBackNewBanner: () -> Bool = { false }

    private init() {}

    func attach(to live: LiveState) {
        self.live = live
        live.$backfilling
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak live] on in
                guard let self, let live else { return }
                if on {
                    self.syncStarted(live)
                } else {

                    DispatchQueue.main.async { self.syncEnded(live) }
                }
            }
            .store(in: &cancellables)
        live.$syncChunksThisSession
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak live] chunks in
                guard let self, let live, live.backfilling else { return }
                self.pushProgress(live, chunks: chunks)
            }
            .store(in: &cancellables)
    }

    func startFromShortcut(live: LiveState) {
        adoptExisting()
        startedAt = Date()
        request(state: live.backfilling ? state(syncing(live)) : state(SyncActivityCopy.connecting()))
    }

    func shortcutDidNotStart() {
        guard let activity else { return }
        end(activity, with: state(SyncActivityCopy.notStarted()))
    }

    func reconcile(live: LiveState) {
        adoptExisting()
        guard let activity, !live.backfilling,
              activity.content.state.phase == .connecting,
              Date().timeIntervalSince(activity.content.state.startedAt) > Self.staleAfter else { return }
        shortcutDidNotStart()
    }

    private func syncStarted(_ live: LiveState) {
        adoptExisting()

        if activity == nil, StrapHistoryHold.isHeld(historyEmpty: live.historySyncExperimental,
                                                    firmware: live.strapFirmware,
                                                    lockStatus: live.strapLockStatus) { return }
        if let activity {

            if activity.content.state.phase == .connecting { startedAt = activity.content.state.startedAt }
            push(activity, state(syncing(live)))
            return
        }

        if UIApplication.shared.applicationState == .active, !holdsBackNewBanner() {
            startedAt = Date()
            request(state: state(syncing(live)))
            return
        }

        if AuraBannerFocus.shared.carries, UnitPrefs.syncLiveActivityEnabled() {
            startedAt = Date()
            let s = state(syncing(live))
            lastPush = Date(); lastPushedChunks = s.chunks
            AuraBannerFocus.shared.setSync(s)
        }

    }

    private func pushProgress(_ live: LiveState, chunks: Int) {
        if activity == nil, AuraBannerFocus.shared.sync != nil {
            guard chunks != lastPushedChunks, Date().timeIntervalSince(lastPush) >= Self.chunkMinInterval else { return }
            let s = state(syncing(live))
            lastPush = Date(); lastPushedChunks = s.chunks
            AuraBannerFocus.shared.setSync(s)
            return
        }
        guard let activity, chunks != lastPushedChunks,
              Date().timeIntervalSince(lastPush) >= Self.chunkMinInterval else { return }
        push(activity, state(syncing(live)))
    }

    private func syncEnded(_ live: LiveState) {
        if activity == nil, AuraBannerFocus.shared.sync != nil {
            let chunks = max(lastPushedChunks, live.syncChunksThisSession, 0)
            AuraBannerFocus.shared.setSync(state(SyncActivityCopy.final(lastSyncError: live.lastSyncError, chunks: chunks)),
                                           until: Date().addingTimeInterval(Self.finalShownFor))
            lastPushedChunks = -1
            return
        }
        guard let activity else { return }
        let chunks = max(lastPushedChunks, live.syncChunksThisSession, 0)
        end(activity, with: state(SyncActivityCopy.final(lastSyncError: live.lastSyncError, chunks: chunks)))
    }

    private func syncing(_ live: LiveState) -> SyncActivityCopy.Line {
        SyncActivityCopy.syncing(chunks: live.syncChunksThisSession, pagesBehind: live.pagesBehindAtConnect)
    }

    private func state(_ line: SyncActivityCopy.Line) -> SyncActivityAttributes.ContentState {
        .init(phase: SyncActivityAttributes.Phase(rawValue: line.phase.rawValue) ?? .syncing,
              chunks: line.chunks, startedAt: startedAt, status: line.status, detail: line.detail)
    }

    private func adoptExisting() {
        if activity == nil { activity = Activity<SyncActivityAttributes>.activities.first }
    }

    private func request(state: SyncActivityAttributes.ContentState) {

        guard authInfo.areActivitiesEnabled else {
            live?.append(log: "Sync activity: not started — Live Activities are off for NOOP in iOS Settings")
            return
        }
        guard UnitPrefs.syncLiveActivityEnabled() else {
            live?.append(log: "Sync activity: not started — \"Strap sync\" is off in NOOP Settings → Live notifications")
            return
        }
        if let activity { push(activity, state); return }
        guard !isStarting else { return }
        isStarting = true
        do {
            activity = try Activity.request(
                attributes: SyncActivityAttributes(title: String(localized: "Strap sync")),
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter)),
                pushType: nil)
            lastPush = Date()
            lastPushedChunks = state.chunks
            live?.append(log: "Sync activity: started (\(state.phase.rawValue), app state \(UIApplication.shared.applicationState.rawValue))")
        } catch {
            activity = nil
            live?.append(log: "Sync activity: request refused — \(error) (app state \(UIApplication.shared.applicationState.rawValue))")
        }
        isStarting = false
    }

    private func push(_ activity: Activity<SyncActivityAttributes>, _ state: SyncActivityAttributes.ContentState) {
        lastPush = Date()
        lastPushedChunks = state.chunks
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter))
        Task { await activity.update(content) }
    }

    private func end(_ activity: Activity<SyncActivityAttributes>, with state: SyncActivityAttributes.ContentState) {
        Task { await activity.end(ActivityContent(state: state, staleDate: nil),
                                  dismissalPolicy: .after(Date().addingTimeInterval(Self.finalShownFor))) }
        self.activity = nil
        lastPushedChunks = -1
    }
}
#endif
