#if os(iOS)
import Combine
import Foundation

@MainActor
final class SyncKeepAwake {
    static let shared = SyncKeepAwake()

    private var cancellable: AnyCancellable?

    private init() {}

    func attach(to live: LiveState) {
        let key = ScreenIdle.strapSyncKeepAwakeKey
        let enabled = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .map { _ in UserDefaults.standard.bool(forKey: key) }
            .prepend(UserDefaults.standard.bool(forKey: key))
        cancellable = live.$backfilling
            .combineLatest(enabled)
            .map { backfilling, on in backfilling && on }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { hold in
                MainActor.assumeIsolated { ScreenIdle.hold(.strapSync, hold) }
            }
    }
}
#endif
