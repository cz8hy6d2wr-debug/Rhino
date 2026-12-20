import Foundation

public enum ImportTrace {

    public static let traceVersion = 1

    public static func parserVersionLine(sourceKind: DataSourceKind, importerVersion: Int) -> String {
        "import parser=\(sourceKind.rawValue) v=\(importerVersion) traceV=\(traceVersion)"
    }

    public static func fileMetaLine(sourceKind: DataSourceKind, ext: String, sizeBytes: Int) -> String {
        "import file kind=\(sourceKind.rawValue) ext=\(safeExt(ext)) size=\(sizeBucket(sizeBytes))"
    }

    public static func stageLine(category: String, rowsIn: Int, rowsOut: Int) -> String {
        let note = rowsOut < rowsIn ? " (\(rowsIn - rowsOut) not written)" : " (all written)"
        return "import stage=\(category) rowsIn=\(rowsIn) rowsOut=\(rowsOut)\(note)"
    }

    public static func columnCoverageLine(stage: String, rows: Int, counts: [(String, Int)]) -> String {

        let head = "import columns stage=\(stage) rows=\(rows)"
        let body = counts.map { "\($0.0)=\($0.1)" }.joined(separator: " ")
        let absent = counts.filter { $0.1 == 0 }.map(\.0)
        let tail = absent.isEmpty ? "" : " — ABSENT: \(absent.joined(separator: ", "))"
        return body.isEmpty ? head : "\(head) \(body)\(tail)"
    }

    public static func rejectLine(droppedRows: Int, skippedSpans: Int) -> String {
        "import rejects droppedRows=\(droppedRows) skippedSpans=\(skippedSpans)"
    }

    public static func dayDeltaLine(category: String, daysMapped: Int, daysPersisted: Int) -> String {
        let note = daysPersisted < daysMapped ? " (\(daysMapped - daysPersisted) days not persisted)" : " (all days persisted)"
        return "import dayDelta stage=\(category) daysMapped=\(daysMapped) daysPersisted=\(daysPersisted)\(note)"
    }

    public static func firstFailingRowLine(category: String,
                                           rowIndex: Int,
                                           headerKeys: [String],
                                           rawCells: [String]) -> String? {
        guard !rawCells.isEmpty else { return nil }
        let masked = rawCells.prefix(maxSampleCells).map { redactCell($0) }
        let cols = headerKeys.prefix(maxSampleCells).joined(separator: ",")
        let shape = cols.isEmpty ? "" : " cols=[\(capped(cols))]"
        return "import firstFailingRow stage=\(category) row=\(rowIndex)\(shape) "
            + "masked=[\(capped(masked.joined(separator: ",")))]"
    }

    public static func failingFileSampleLines(sourceKind: DataSourceKind, rawSample: String) -> [String] {
        let masked = redactSample(rawSample)
        guard !masked.isEmpty else { return [] }
        return ["import failingFileSample kind=\(sourceKind.rawValue) bytes=\(sizeBucket(rawSample.utf8.count)) "
            + "sample=[\(masked)]"]
    }

    static let maxSampleCells = 12

    static let maxSampleChars = 200

    static func redactCell(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            if ch.isNumber { out.append("#") }
            else if ch.isLetter { out.append("x") }
            else { out.append(ch) }
        }
        return out
    }

    static func redactSample(_ s: String) -> String {

        let oneLine = s.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        return capped(redactCell(oneLine))
    }

    static func capped(_ s: String) -> String {
        if s.count <= maxSampleChars { return s }
        return String(s.prefix(maxSampleChars)) + "..."
    }

    static func sizeBucket(_ bytes: Int) -> String {
        switch bytes {
        case ..<0:            return "?"
        case 0..<1_024:       return "<1KB"
        case 1_024..<10_240:  return "1-10KB"
        case 10_240..<102_400: return "10-100KB"
        case 102_400..<1_048_576: return "100KB-1MB"
        case 1_048_576..<10_485_760: return "1-10MB"
        case 10_485_760..<104_857_600: return "10-100MB"
        case 104_857_600..<1_073_741_824: return "100MB-1GB"
        default:              return ">1GB"
        }
    }

    static func safeExt(_ ext: String) -> String {
        let t = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        return t.isEmpty ? "none" : String(t.prefix(8))
    }
}

public enum ImportReadout {

    public static func lastImportSummary(taggedTail: [String]) -> String? {

        var parserFrag: String?
        for line in taggedTail.reversed() {
            if let r = line.range(of: "import parser=") {
                parserFrag = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        guard let parser = parserFrag else { return nil }

        var stageFrag: String?
        for line in taggedTail.reversed() {
            if let r = line.range(of: "import stage=") {
                stageFrag = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        var dayFrag: String?
        for line in taggedTail.reversed() {
            if let r = line.range(of: "import dayDelta ") {
                dayFrag = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                break
            }
        }

        var out = "parser=\(parser)"
        if let stageFrag { out += " · stage=\(stageFrag)" }
        if let dayFrag { out += " · \(dayFrag)" }
        return out
    }
}
