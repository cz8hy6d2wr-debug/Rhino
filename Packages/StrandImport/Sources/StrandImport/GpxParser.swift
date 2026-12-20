import Foundation
#if canImport(FoundationXML)

import FoundationXML
#endif

enum GpxParser {

    static func parse(data: Data) -> ActivityFileImportResult {
        let delegate = GpxDelegate()
        let parser = XMLParser(data: BOM.stripUTF8(data))
        parser.delegate = delegate

        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never

        let ok = parser.parse()

        if delegate.aborted {
            return ActivityFileImportResult(activity: nil, kind: .gpx, skipped: delegate.skipped)
        }
        _ = ok
        return ActivityFileImporter.build(
            kind: .gpx,
            samples: delegate.samples,
            sportHint: delegate.sport,
            summaryDistanceM: nil,
            summaryEnergyKcal: nil,
            summaryAvgHr: nil,
            summaryMaxHr: nil,
            summaryAscentM: nil,
            skipped: delegate.skipped
        )
    }
}

private final class GpxDelegate: NSObject, XMLParserDelegate {
    var samples: [ActivityFileImporter.TrackSample] = []
    var sport: String?
    var skipped = 0
    var aborted = false

    private var depth = 0
    private var text = ""
    private var inTrkpt = false
    private var curLat: Double?
    private var curLon: Double?
    private var curEle: Double?
    private var curTime: Date?
    private var curHr: Int?

    private var elementStack: [String] = []

    private let maxDepth = 64

    private static func localName(_ name: String) -> String {
        if let colon = name.lastIndex(of: ":") {
            return String(name[name.index(after: colon)...]).lowercased()
        }
        return name.lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        depth += 1
        if depth > maxDepth { aborted = true; parser.abortParsing(); return }
        text = ""
        let local = Self.localName(elementName)
        elementStack.append(local)

        switch local {
        case "trkpt", "rtept", "wpt":
            inTrkpt = true
            curLat = attributeDict["lat"].flatMap(Double.init)
            curLon = attributeDict["lon"].flatMap(Double.init)
            curEle = nil; curTime = nil; curHr = nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {

        if text.count < 4096 { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        defer {
            depth -= 1
            if !elementStack.isEmpty { elementStack.removeLast() }
        }
        if aborted { return }
        let local = Self.localName(elementName)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        switch local {
        case "ele":
            if inTrkpt, let v = Double(trimmed), v.isFinite { curEle = v }
        case "time":
            if inTrkpt { curTime = Self.parseTime(trimmed) }
        case "hr":

            if inTrkpt { curHr = ActivityFileImporter.validHr(Double(trimmed)) }
        case "heartrate":
            if inTrkpt, curHr == nil { curHr = ActivityFileImporter.validHr(Double(trimmed)) }
        case "type":

            if sport == nil, !trimmed.isEmpty, !inTrkpt || elementStack.contains("trk") { sport = trimmed }
        case "trkpt", "rtept", "wpt":
            finishPoint()
            inTrkpt = false
        default:
            break
        }
        text = ""
    }

    private func finishPoint() {
        guard let point = ActivityFileImporter.validCoordinate(lat: curLat, lon: curLon) else {

            if curTime != nil || curHr != nil {
                appendSample(.init(time: curTime, point: nil, elevationM: curEle, hr: curHr))
            } else {
                skipped += 1
            }
            return
        }
        appendSample(.init(time: curTime, point: point, elevationM: curEle, hr: curHr))
    }

    private func appendSample(_ s: ActivityFileImporter.TrackSample) {
        if samples.count >= ActivityFileImporter.maxPoints { aborted = true; return }
        samples.append(s)
    }

    static func parseTime(_ raw: String) -> Date? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return WhoopTime.parse(t, offsetMinutes: 0)
    }
}
