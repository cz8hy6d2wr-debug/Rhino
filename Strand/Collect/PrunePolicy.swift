import Foundation

enum PrunePolicy {
    static let keepWindowSeconds = 24 * 3600
    static let maxUnsyncedBytes = 50 * 1024 * 1024
}
