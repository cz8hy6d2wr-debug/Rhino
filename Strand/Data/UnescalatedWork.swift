import Foundation

func runUnescalated<T: Sendable>(
    priority: TaskPriority = .utility,
    _ work: @escaping @Sendable () async -> T
) async -> T {
    await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
        Task.detached(priority: priority) { continuation.resume(returning: await work()) }
    }
}
