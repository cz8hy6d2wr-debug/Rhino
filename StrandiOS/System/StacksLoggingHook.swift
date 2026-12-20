import Foundation

@MainActor
enum StacksLoggingHook {
    static func install() {
        StacksLogging.toggle = { id in await toggle(id) }
    }

    static func toggle(_ id: String) async {

        var model = AppModel.shared
        for _ in 0..<40 where model == nil {
            try? await Task.sleep(for: .milliseconds(200))
            model = AppModel.shared
        }
        guard let model else { return }
        let store = NoopStacksStore.shared

        await store.reload(repo: model.repo)
        guard let item = store.items.first(where: { $0.id == id }) else { return }
        await store.toggle(item, repo: model.repo, navigation: nil)
    }
}
