import Foundation

public enum StreamReadCap {

    public static let lookbackSeconds = 30 * 3_600

    public static let forwardSeconds = 24 * 3_600

    public static let windowSeconds = lookbackSeconds + forwardSeconds

    public static let hrRowsPerSecond = 1.0

    public static let rrRowsPerSecond = 2.0

    public static let gravityRowsPerSecond = 1.0

    public static let headroom = 1.5

    public static let skin = 200_000

    public static func cap(rowsPerSecond: Double) -> Int {
        Int((Double(windowSeconds) * rowsPerSecond * headroom).rounded(.up))
    }

    public static let hr = cap(rowsPerSecond: hrRowsPerSecond)

    public static let rr = cap(rowsPerSecond: rrRowsPerSecond)

    public static let gravity = cap(rowsPerSecond: gravityRowsPerSecond)
}
