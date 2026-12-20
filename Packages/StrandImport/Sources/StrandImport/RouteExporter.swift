import Foundation

public enum RouteExporter {

    public enum Format: String, Sendable, Equatable {
        case gpx, fit
        public var ext: String { rawValue }
        public var label: String { self == .gpx ? "GPX" : "FIT" }
    }

    public struct Leg: Sendable, Equatable, Codable {
        public var startTs: Int
        public var endTs: Int
        public var sport: String
        public init(startTs: Int, endTs: Int, sport: String) {
            self.startTs = startTs
            self.endTs = endTs
            self.sport = sport
        }
    }

    static let fitEpoch = 631_065_600

    static let semiPerDeg = 2_147_483_648.0 / 180.0

    public static func render(
        _ format: Format,
        route: [RoutePoint],
        startTs: Int,
        endTs: Int,
        sport: String?,
        distanceM: Double? = nil,
        energyKcal: Double? = nil,
        avgHr: Int? = nil,
        maxHr: Int? = nil,
        timed: [TCXExporter.RouteSample]? = nil,
        hr: [ActivityHRSample] = [],
        power: [TCXExporter.SensorSample] = [],
        cadence: [TCXExporter.SensorSample] = [],
        legs: [Leg] = []
    ) -> Data {

        guard (timed?.count ?? 0) >= 2 || !hr.isEmpty || !power.isEmpty || !cadence.isEmpty else {
            switch format {
            case .gpx:
                return Data(buildGpx(route: route, startTs: startTs, endTs: endTs, sport: sport).utf8)
            case .fit:
                return buildFit(route: route, startTs: startTs, endTs: endTs, sport: sport,
                                distanceM: distanceM, energyKcal: energyKcal, avgHr: avgHr, maxHr: maxHr)
            }
        }

        let source = (timed?.count ?? 0) >= 2 ? timed! : legacyPoints(route, startTs, endTs).map {
            TCXExporter.RouteSample(ts: $0.ts, lat: $0.p.lat!, lon: $0.p.lon!)
        }
        let fixes = source.filter { $0.ts >= startTs && $0.ts <= endTs && $0.lat.isFinite && $0.lon.isFinite }
            .sorted { $0.ts < $1.ts }
        let samples = hr.filter { $0.ts >= startTs && $0.ts <= endTs && $0.bpm > 0 }.sorted { $0.ts < $1.ts }
        let tl = TCXExporter.timeline(samples: samples, fixes: fixes,
                                      power: TCXExporter.clean(power, startTs, endTs),
                                      cadence: TCXExporter.clean(cadence, startTs, endTs))
        let points = tl.order.map { (ts: $0, p: tl.points[$0]!) }
        switch format {
        case .gpx:
            return Data(gpx(points, startTs: startTs, sport: sport).utf8)
        case .fit:
            return fit(points, perPointDistance: (timed?.count ?? 0) >= 2, startTs: startTs, endTs: endTs, sport: sport,
                       distanceM: distanceM, energyKcal: energyKcal, avgHr: avgHr, maxHr: maxHr, legs: legs)
        }
    }

    static func legacyPoints(_ route: [RoutePoint], _ startTs: Int, _ endTs: Int)
        -> [(ts: Int, p: TCXExporter.Point)] {
        let times = interpolatedTimes(route.count, startTs, endTs)
        return route.indices.map { (ts: times[$0], p: TCXExporter.Point(lat: route[$0].lat, lon: route[$0].lon)) }
    }

    public static func buildGpx(
        route: [RoutePoint],
        startTs: Int,
        endTs: Int,
        sport: String?
    ) -> String {
        gpx(legacyPoints(route, startTs, endTs), startTs: startTs, sport: sport)
    }

    static func gpx(_ points: [(ts: Int, p: TCXExporter.Point)], startTs: Int, sport: String?) -> String {
        let canon = canonicalSport(sport)
        let withHr = points.contains { $0.p.lat != nil && ($0.p.bpm != nil || $0.p.cad != nil) }
        let tpx = "http://www.garmin.com/xmlschemas/TrackPointExtension/v1"
        var s = ""
        s += "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        s += "<gpx version=\"1.1\" creator=\"NOOP\" xmlns=\"http://www.topografix.com/GPX/1/1\""
        s += withHr ? " xmlns:gpxtpx=\"\(tpx)\">\n" : ">\n"
        s += "  <metadata>\n    <time>\(iso(startTs))</time>\n  </metadata>\n"
        s += "  <trk>\n"
        s += "    <name>\(xmlEscape(displaySport(canon)))</name>\n"
        s += "    <type>\(xmlEscape(canon))</type>\n"
        s += "    <trkseg>\n"
        for (ts, p) in points {
            guard let lat = p.lat, let lon = p.lon else { continue }
            s += "      <trkpt lat=\"\(coord(lat))\" lon=\"\(coord(lon))\">"
            if let a = p.altM { s += "<ele>\(String(format: "%.1f", a))</ele>" }
            s += "<time>\(iso(ts))</time>"
            if p.bpm != nil || p.cad != nil {
                s += "<extensions><gpxtpx:TrackPointExtension>"
                if let bpm = p.bpm { s += "<gpxtpx:hr>\(bpm)</gpxtpx:hr>" }
                if let c = p.cad { s += "<gpxtpx:cad>\(c)</gpxtpx:cad>" }
                s += "</gpxtpx:TrackPointExtension></extensions>"
            }
            s += "</trkpt>\n"
        }
        s += "    </trkseg>\n  </trk>\n</gpx>\n"
        return s
    }

    public static func buildFit(
        route: [RoutePoint],
        startTs: Int,
        endTs: Int,
        sport: String?,
        distanceM: Double? = nil,
        energyKcal: Double? = nil,
        avgHr: Int? = nil,
        maxHr: Int? = nil
    ) -> Data {
        fit(legacyPoints(route, startTs, endTs), perPointDistance: false, startTs: startTs, endTs: endTs,
            sport: sport, distanceM: distanceM, energyKcal: energyKcal, avgHr: avgHr, maxHr: maxHr)
    }

    static func fit(
        _ points: [(ts: Int, p: TCXExporter.Point)],
        perPointDistance: Bool,
        startTs: Int,
        endTs: Int,
        sport: String?,
        distanceM: Double?,
        energyKcal: Double?,
        avgHr: Int?,
        maxHr: Int?,
        legs: [Leg] = []
    ) -> Data {
        var body: [UInt8] = []

        defn(&body, local: 0, global: 0, fields: [(0, 1, 0x00), (1, 2, 0x84), (4, 4, 0x86)])
        body.append(0)
        u8(&body, 4); u16(&body, 255); u32(&body, fitTime(startTs))

        var current: [(Int, Int, Int)]?
        for (ts, p) in points {
            let pos = p.lat.flatMap { lat in p.lon.map { (lat, $0) } }
            let dist = perPointDistance ? p.distM : nil
            var fields: [(Int, Int, Int)] = [(253, 4, 0x86)]
            if pos != nil { fields += [(0, 4, 0x85), (1, 4, 0x85)] }
            if p.altM != nil { fields.append((2, 2, 0x84)) }
            if p.bpm != nil { fields.append((3, 1, 0x02)) }
            if p.cad != nil { fields.append((4, 1, 0x02)) }
            if dist != nil { fields.append((5, 4, 0x86)) }
            if p.watts != nil { fields.append((7, 2, 0x84)) }
            if fields.count == 1 { continue }
            if current.map({ $0.map(\.0) != fields.map(\.0) }) ?? true {
                defn(&body, local: 1, global: 20, fields: fields)
                current = fields
            }
            body.append(1)
            u32(&body, fitTime(ts))
            if let (lat, lon) = pos { s32(&body, semicircles(lat)); s32(&body, semicircles(lon)) }
            if let a = p.altM { u16(&body, UInt16(min(max(0, ((a + 500) * 5).rounded()), 65534))) }
            if let bpm = p.bpm { u8(&body, min(max(bpm, 0), 254)) }
            if let c = p.cad { u8(&body, min(max(c, 0), 254)) }
            if let d = dist { u32(&body, UInt32(min(max(0, (d * 100).rounded()), 4_294_967_294))) }
            if let w = p.watts { u16(&body, UInt16(min(max(w, 0), 65534))) }
        }

        let multi = legs.count >= 2
        let parts = multi ? legs.sorted { $0.startTs < $1.startTs } : [Leg(startTs: startTs, endTs: endTs, sport: sport ?? "")]
        let total = Double(max(1, endTs - startTs))
        for (i, leg) in parts.enumerated() {
            let last = i == parts.count - 1
            let inLeg = points.filter { $0.ts >= leg.startTs && (last ? $0.ts <= leg.endTs : $0.ts < leg.endTs) }
            let bpms = inLeg.compactMap(\.p.bpm)
            let dists = inLeg.compactMap(\.p.distM)
            let legDistance: Double? = !multi ? distanceM
                : perPointDistance ? dists.last.map { $0 - (dists.first ?? 0) } : nil
            let legKcal: Double? = !multi ? energyKcal
                : energyKcal.map { $0 * Double(max(0, leg.endTs - leg.startTs)) / total }
            let legAvg = !multi ? avgHr : bpms.isEmpty ? nil : bpms.reduce(0, +) / bpms.count
            let legMax = !multi ? maxHr : bpms.max()

            let elapsedMs = UInt32(max(0, leg.endTs - leg.startTs)) &* 1000
            let distCenti: UInt32? = legDistance.map { UInt32(max(0, ($0 * 100.0).rounded())) }

            if i == 0 {
                defn(&body, local: 2, global: 19, fields: [(253, 4, 0x86), (2, 4, 0x86), (7, 4, 0x86), (9, 4, 0x86)])
            }
            body.append(2)
            u32(&body, fitTime(leg.endTs)); u32(&body, fitTime(leg.startTs)); u32(&body, elapsedMs)
            u32(&body, distCenti ?? 0xFFFF_FFFF)

            var sf: [(Int, Int, Int)] = []
            var sd: [UInt8] = []
            sf.append((253, 4, 0x86)); u32(&sd, fitTime(leg.endTs))
            sf.append((2, 4, 0x86)); u32(&sd, fitTime(leg.startTs))
            sf.append((7, 4, 0x86)); u32(&sd, elapsedMs)
            sf.append((5, 1, 0x00)); u8(&sd, fitSport(canonicalSport(leg.sport)))
            if let distCenti { sf.append((9, 4, 0x86)); u32(&sd, distCenti) }
            if let legKcal { sf.append((11, 2, 0x84)); u16(&sd, UInt16(min(max(0, legKcal.rounded()), 65534))) }
            if let legAvg { sf.append((16, 1, 0x02)); u8(&sd, min(max(legAvg, 0), 254)) }
            if let legMax { sf.append((17, 1, 0x02)); u8(&sd, min(max(legMax, 0), 254)) }

            if multi { sf += [(25, 2, 0x84), (26, 2, 0x84)]; u16(&sd, UInt16(i)); u16(&sd, 1) }
            defn(&body, local: 3, global: 18, fields: sf)
            body.append(3)
            body.append(contentsOf: sd)
        }

        defn(&body, local: 4, global: 34, fields: [(253, 4, 0x86), (1, 2, 0x84), (2, 1, 0x00)])
        body.append(4)
        u32(&body, fitTime(endTs)); u16(&body, UInt16(parts.count)); u8(&body, 0)

        var out: [UInt8] = []
        u8(&out, 12); u8(&out, 0x20); u16(&out, 2140); u32(&out, UInt32(body.count))
        out.append(contentsOf: Array(".FIT".utf8))
        out.append(contentsOf: body)
        let crc = fitCrc(out)
        u16(&out, UInt16(crc))
        return Data(out)
    }

    static func interpolatedTimes(_ n: Int, _ startTs: Int, _ endTs: Int) -> [Int] {
        if n <= 0 { return [] }
        if n == 1 { return [startTs] }
        let span = Double(max(0, endTs - startTs))
        return (0..<n).map { i in startTs + Int((span * Double(i) / Double(n - 1)).rounded()) }
    }

    private static func fitTime(_ unix: Int) -> UInt32 {
        UInt32(min(max(0, unix - fitEpoch), 0xFFFF_FFFF))
    }

    private static func semicircles(_ deg: Double) -> Int32 {
        let v = (deg * semiPerDeg).rounded(.toNearestOrAwayFromZero)
        if v >= Double(Int32.max) { return Int32.max }
        if v <= Double(Int32.min) { return Int32.min }
        return Int32(v)
    }

    static func iso(_ unix: Int) -> String {
        let days = Int(floor(Double(unix) / 86400.0))
        let secOfDay = unix - days * 86400
        let hh = secOfDay / 3600, mm = (secOfDay % 3600) / 60, ss = secOfDay % 60

        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let y0 = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = m <= 2 ? y0 + 1 : y0
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02dZ", y, m, d, hh, mm, ss)
    }

    private static func coord(_ v: Double) -> String { String(format: "%.6f", v) }

    static func canonicalSport(_ sport: String?) -> String {
        let s = (sport ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch s {
        case "", "other": return "other"
        case "run", "running", "jog", "jogging", "treadmill": return "run"
        case "cycle", "cycling", "bike", "biking", "ride", "spinning": return "cycle"
        case "walk", "walking", "rucking": return "walk"
        case "hike", "hiking": return "hike"
        case "transition": return "transition"
        case "swim", "swimming": return "swim"
        default: return s
        }
    }

    private static func displaySport(_ canon: String) -> String {
        canon.isEmpty ? canon : canon.prefix(1).uppercased() + canon.dropFirst()
    }

    private static func fitSport(_ canon: String) -> Int {
        switch canon {
        case "run": return 1
        case "cycle": return 2
        case "swim": return 5
        case "walk": return 11
        case "hike": return 15
        case "transition": return 3
        default: return 0
        }
    }

    private static func xmlEscape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count + 8)
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(c)
            }
        }
        return out
    }

    private static func defn(_ b: inout [UInt8], local: Int, global: Int,
                             fields: [(Int, Int, Int)]) {
        u8(&b, 0x40 | (local & 0x0F))
        u8(&b, 0)
        u8(&b, 0)
        u16(&b, UInt16(global))
        u8(&b, fields.count)
        for f in fields { u8(&b, f.0); u8(&b, f.1); u8(&b, f.2) }
    }

    private static func u8(_ b: inout [UInt8], _ v: Int) { b.append(UInt8(v & 0xFF)) }
    private static func u16(_ b: inout [UInt8], _ v: UInt16) {
        b.append(UInt8(v & 0xFF)); b.append(UInt8((v >> 8) & 0xFF))
    }
    private static func u32(_ b: inout [UInt8], _ v: UInt32) {
        b.append(UInt8(v & 0xFF)); b.append(UInt8((v >> 8) & 0xFF))
        b.append(UInt8((v >> 16) & 0xFF)); b.append(UInt8((v >> 24) & 0xFF))
    }
    private static func s32(_ b: inout [UInt8], _ v: Int32) { u32(&b, UInt32(bitPattern: v)) }

    static func fitCrc(_ data: [UInt8]) -> Int {
        let table = [
            0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
            0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
        ]
        var crc = 0
        for byte in data {
            let b = Int(byte)
            var tmp = table[crc & 0xF]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ tmp ^ table[b & 0xF]
            tmp = table[crc & 0xF]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ tmp ^ table[(b >> 4) & 0xF]
        }
        return crc & 0xFFFF
    }
}
