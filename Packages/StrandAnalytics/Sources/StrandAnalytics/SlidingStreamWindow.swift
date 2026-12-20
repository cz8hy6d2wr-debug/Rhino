import Foundation

public final class SlidingStreamWindow<T> {

    private let tsOf: (T) -> Int
    private let limit: Int

    private let read: (String, Int, Int) async -> [T]?

    private var owner: String?
    private var from = 0
    private var to = 0
    private var truncated = false
    private var rows: [T] = []

    public private(set) var rowsServed = 0

    public private(set) var ownerFlips = 0

    public private(set) var reuseOffReads = 0

    public private(set) var rowsRead = 0

    public private(set) var truncatedReads = 0

    public init(tsOf: @escaping (T) -> Int, limit: Int, read: @escaping (String, Int, Int) async -> [T]?) {
        self.tsOf = tsOf
        self.limit = limit
        self.read = read
    }

    public func rows(owner: String, from: Int, to: Int, allowReuse: Bool = true) async -> [T] {

        if !allowReuse {
            reuseOffReads += 1
            _ = failedRead()
            guard let full = await read(owner, from, to) else { return [] }
            rowsRead += full.count
            if full.count >= limit { truncatedReads += 1 }
            return full
        }
        if let cached = self.owner, cached != owner { ownerFlips += 1 }
        let plan = WindowedStreamPlan.plan(cachedOwner: self.owner, cachedFrom: self.from,
                                           cachedTo: self.to, cachedTruncated: truncated,
                                           owner: owner, from: from, to: to)
        let result: [T]
        let nowTruncated: Bool
        switch plan {
        case .serve:
            result = rows.filter { tsOf($0) >= from && tsOf($0) <= to }
            nowTruncated = false
            rowsServed += result.count
        case let .extend(readFrom, readTo):
            guard let head = await read(owner, readFrom, readTo) else { return failedRead() }
            rowsRead += head.count
            if head.count >= limit {

                guard let full = await read(owner, from, to) else { return failedRead() }
                rowsRead += full.count
                result = full
                nowTruncated = full.count >= limit
            } else {

                var out: [T] = []
                out.reserveCapacity(head.count + rows.count)
                for r in head where tsOf(r) >= from && tsOf(r) <= to { out.append(r) }
                for r in rows where tsOf(r) >= from && tsOf(r) <= to { out.append(r) }
                result = out
                nowTruncated = false
                rowsServed += max(0, result.count - head.count)
            }
        case .fullRead:
            guard let full = await read(owner, from, to) else { return failedRead() }
            rowsRead += full.count
            result = full
            nowTruncated = full.count >= limit
        }
        self.owner = owner
        self.from = from
        self.to = to
        self.truncated = nowTruncated
        if nowTruncated { truncatedReads += 1 }
        self.rows = result
        return result
    }

    private func failedRead() -> [T] {
        owner = nil

        from = 0
        to = 0
        rows = []
        truncated = false
        return []
    }
}
