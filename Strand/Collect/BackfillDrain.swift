import Foundation

@MainActor
final class BackfillDrain {
    private var queue: [[UInt8]] = []

    private var draining = false

    private var link = 0

    private var lastDrain: Task<Void, Never>?

    private var ingestLink: Int?

    private var runningDrains = 0
    private let batchSize: Int
    private let ingest: ([UInt8]) async -> Void

    private let afterIngest: () -> Bool
    private let log: (String) -> Void

    init(batchSize: Int, ingest: @escaping ([UInt8]) async -> Void, afterIngest: @escaping () -> Bool,
         log: @escaping (String) -> Void = { _ in }) {
        self.batchSize = batchSize
        self.ingest = ingest
        self.afterIngest = afterIngest
        self.log = log
    }

    var ingestOutlivedItsLink: Bool { ingestLink.map { $0 != link } ?? false }

    func route(_ frame: [UInt8]) {
        queue.append(frame)
        guard !draining else { return }
        draining = true
        let previous = lastDrain
        let started = link
        if runningDrains > 0 {

            log("Backfill: this link's offload waits for the previous link's drain, still in an ingest")
        }
        runningDrains += 1
        lastDrain = Task { @MainActor in
            await previous?.value
            await self.drain(link: started)
            self.runningDrains -= 1
        }
    }

    func dropQueued() {
        queue.removeAll()
    }

    func linkEnded() {
        queue.removeAll()
        draining = false
        link &+= 1
    }

    func settle() async {
        await lastDrain?.value
    }

    private func drain(link started: Int) async {
        while !queue.isEmpty {

            guard link == started else { return }
            let count = min(batchSize, queue.count)
            let batch = Array(queue.prefix(count))
            queue.removeFirst(count)

            for (i, f) in batch.enumerated() {
                ingestLink = started
                await ingest(f)
                ingestLink = nil
                guard link == started else {

                    let dropped = batch.count - i - 1
                    log("Backfill: the link ended during an ingest; its drain stops here"
                        + (dropped > 0 ? " and \(dropped) frame(s) of that link are not ingested" : ""))
                    return
                }
                if !afterIngest() {
                    queue.removeAll(keepingCapacity: true)
                    break
                }
            }

            if !queue.isEmpty {
                await Task.yield()
            }
        }
        if link == started { draining = false }
    }
}
