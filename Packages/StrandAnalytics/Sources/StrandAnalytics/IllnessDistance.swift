import Foundation

public enum IllnessDistance {

    public static let distanceThreshold: Double = 2.5

    public static let minDeviatingFeatures: Int = 2

    public static let featureZThreshold: Double = 2.0

    public static let ridge: Double = 1e-6

    public struct FeatureVector: Equatable, Sendable {
        public var restingHR: Double?
        public var rmssd: Double?
        public var skinTemp: Double?
        public var respiration: Double?
        public init(restingHR: Double? = nil, rmssd: Double? = nil,
                    skinTemp: Double? = nil, respiration: Double? = nil) {
            self.restingHR = restingHR; self.rmssd = rmssd
            self.skinTemp = skinTemp; self.respiration = respiration
        }

        var present: [Double] {
            [restingHR, rmssd, skinTemp, respiration].compactMap { $0 }
        }
    }

    public struct Result: Equatable, Sendable {

        public let distance: Double

        public let deviatingFeatures: Int

        public let fires: Bool

        public let usedDiagonalFallback: Bool

        public init(distance: Double, deviatingFeatures: Int, fires: Bool, usedDiagonalFallback: Bool) {
            self.distance = distance; self.deviatingFeatures = deviatingFeatures
            self.fires = fires; self.usedDiagonalFallback = usedDiagonalFallback
        }
    }

    public static func evaluate(features: FeatureVector,
                                correlation: [[Double]]? = nil) -> Result {
        let x = features.present
        let k = x.count
        guard k > 0 else {
            return Result(distance: 0, deviatingFeatures: 0, fires: false, usedDiagonalFallback: false)
        }

        var deviating = 0
        for v in x where v >= featureZThreshold { deviating += 1 }

        var corr: [[Double]]
        let suppliedCorrelation: Bool
        if let c = correlation, c.count == k, c.allSatisfy({ $0.count == k }) {
            corr = c; suppliedCorrelation = true
        } else {
            corr = identity(k); suppliedCorrelation = false
        }

        if suppliedCorrelation { for i in 0..<k { corr[i][i] += ridge } }

        let (inv, fellBack) = invertOrDiagonal(corr)

        var d2 = 0.0
        for i in 0..<k {
            var rowDot = 0.0
            for j in 0..<k { rowDot += inv[i][j] * x[j] }
            d2 += x[i] * rowDot
        }
        if d2 < 0 { d2 = 0 }
        let distance = d2.squareRoot()

        let fires = distance > distanceThreshold && deviating >= minDeviatingFeatures
        return Result(distance: distance, deviatingFeatures: deviating,
                      fires: fires, usedDiagonalFallback: fellBack)
    }

    static func identity(_ n: Int) -> [[Double]] {
        var m = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n { m[i][i] = 1 }
        return m
    }

    static func invertOrDiagonal(_ a: [[Double]]) -> (inverse: [[Double]], fellBack: Bool) {
        let n = a.count

        var m = [[Double]](repeating: [Double](repeating: 0, count: 2 * n), count: n)
        for i in 0..<n {
            for j in 0..<n { m[i][j] = a[i][j] }
            m[i][n + i] = 1
        }
        let eps = 1e-12
        for col in 0..<n {

            var pivotRow = col
            var pivotMag = abs(m[col][col])
            for r in (col + 1)..<n where abs(m[r][col]) > pivotMag {
                pivotMag = abs(m[r][col]); pivotRow = r
            }
            if pivotMag < eps {
                return (diagonalInverse(a), true)
            }
            if pivotRow != col { m.swapAt(col, pivotRow) }
            let pivot = m[col][col]
            for j in 0..<(2 * n) { m[col][j] /= pivot }
            for r in 0..<n where r != col {
                let factor = m[r][col]
                if factor == 0 { continue }
                for j in 0..<(2 * n) { m[r][j] -= factor * m[col][j] }
            }
        }
        var inv = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n { for j in 0..<n { inv[i][j] = m[i][n + j] } }
        return (inv, false)
    }

    static func diagonalInverse(_ a: [[Double]]) -> [[Double]] {
        let n = a.count
        var inv = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n {
            let d = a[i][i]
            inv[i][i] = d > 1e-12 ? 1.0 / d : 1.0
        }
        return inv
    }
}
