import Foundation

@MainActor
enum HealthSyncRefreshCoordinator {
    static func run(sync: () async -> Void, refresh: () async -> Void) async {
        await sync()
        await refresh()
    }
}
