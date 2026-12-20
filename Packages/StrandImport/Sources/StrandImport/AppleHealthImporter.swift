import Foundation
#if canImport(FoundationXML)

import FoundationXML
#endif
import ZIPFoundation

public struct AppleHealthImporter {

    public let retainRawSamples: Bool

    public init(retainRawSamples: Bool = true) {
        self.retainRawSamples = retainRawSamples
    }

    public static let relevantTypes: Set<String> = [
        "HeartRate",
        "RestingHeartRate",
        "HeartRateVariabilitySDNN",
        "WalkingHeartRateAverage",
        "OxygenSaturation",
        "BodyTemperature",
        "AppleSleepingWristTemperature",
        "RespiratoryRate",
        "ActiveEnergyBurned",
        "BasalEnergyBurned",
        "VO2Max",
        "StepCount",
        "SleepAnalysis",

        "BodyMass",
        "BodyFatPercentage",
        "LeanBodyMass",
        "BodyMassIndex",
    ]

    public func `import`(from url: URL) throws -> AppleHealthImportResult {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw ImportError.fileNotFound(url.path)
        }

        if isDir.boolValue {
            guard let xmlURL = findExportXML(inFolder: url) else {
                throw ImportError.missingEntry("export.xml")
            }
            return try importXML(at: xmlURL)
        }

        let ext = url.pathExtension.lowercased()
        if ext == "xml" {
            return try importXML(at: url)
        }
        if ext == "zip" {
            return try importZip(at: url)
        }

        if let z = try? importZip(at: url) { return z }
        return try importXML(at: url)
    }

    public func importXML(at xmlURL: URL) throws -> AppleHealthImportResult {

        guard let raw = InputStream(url: xmlURL) else {
            throw ImportError.fileNotFound(xmlURL.path)
        }

        let sanitizer = SanitizingInputStream(source: raw)
        return try runParser(XMLParser(stream: sanitizer), sanitizer: sanitizer)
    }

    public func importXML(data: Data) throws -> AppleHealthImportResult {

        let sanitizer = SanitizingInputStream(source: InputStream(data: data))
        return try runParser(XMLParser(stream: sanitizer), sanitizer: sanitizer)
    }

    private func importZip(at zipURL: URL) throws -> AppleHealthImportResult {
        let archive: Archive
        do {
            archive = try Archive(url: zipURL, accessMode: .read)
        } catch {
            throw ImportError.notAZipOrFolder(zipURL.path)
        }

        var target: Entry?
        for entry in archive where entry.type == .file {
            if AppleHealthExportLocator.isMainExportEntry(entry.path) {
                target = entry
                break
            }
        }
        guard let entry = target else { throw ImportError.missingEntry("export.xml") }

        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent((Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".scratch",
                                    isDirectory: true)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let tmp = scratch.appendingPathComponent("health-\(UUID().uuidString).xml")
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: tmp) else {
            throw ImportError.xmlParseFailed("could not open a temp file for import")
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        var written = 0
        let cap = 8 << 30
        do {
            _ = try archive.extract(entry, bufferSize: 1 << 20) { chunk in
                written += chunk.count
                if written > cap { throw ImportError.xmlParseFailed("export.xml too large") }
                try handle.write(contentsOf: chunk)
            }
        } catch {
            try? handle.close()
            throw ImportError.xmlParseFailed("could not read export.xml from zip: \(error.localizedDescription)")
        }
        try? handle.close()

        return try importXML(at: tmp)
    }

    private func runParser(
        _ parser: XMLParser,
        sanitizer: SanitizingInputStream? = nil
    ) throws -> AppleHealthImportResult {
        let delegate = HealthXMLDelegate(retainRawSamples: retainRawSamples)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        let ok = parser.parse()

        let scrubbedRuns = sanitizer?.scrubbedRunCount ?? 0

        if !ok || delegate.parseError != nil {

            if delegate.hasAnyRecord {
                return delegate.makeResult(extraSkippedSpans: scrubbedRuns + 1)
            }
            let msg = delegate.parseError?.localizedDescription
                ?? parser.parserError?.localizedDescription
                ?? "unknown error"
            throw ImportError.xmlParseFailed(msg)
        }
        return delegate.makeResult(extraSkippedSpans: scrubbedRuns)
    }

    private func findExportXML(inFolder folder: URL) -> URL? {
        let fm = FileManager.default

        let direct = folder.appendingPathComponent("export.xml")
        if fm.fileExists(atPath: direct.path) { return direct }
        let nested = folder.appendingPathComponent("apple_health_export/export.xml")
        if fm.fileExists(atPath: nested.path) { return nested }

        var localised: [URL] = []
        if let e = fm.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let u as URL in e {
                if u.lastPathComponent.lowercased() == "export.xml" { return u }
                if AppleHealthExportLocator.isMainExportEntry(u.path) { localised.append(u) }
            }
        }
        if localised.count == 1 { return localised[0] }

        let exportSub = folder.appendingPathComponent("apple_health_export")
        for dir in [folder, exportSub] {
            if let only = soleXMLFile(directlyIn: dir) { return only }
        }
        return nil
    }

    private func soleXMLFile(directlyIn dir: URL) -> URL? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return nil }
        let xmls = entries.filter {
            let name = $0.lastPathComponent.lowercased()
            return name.hasSuffix(".xml") && !name.hasSuffix("_cda.xml")
        }
        return xmls.count == 1 ? xmls[0] : nil
    }
}

enum AppleHealthExportLocator {

    static func isMainExportEntry(_ path: String) -> Bool {
        let parts = path.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { $0.lowercased() }
        guard let base = parts.last else { return false }
        if base == "export.xml" { return true }
        guard base.hasSuffix(".xml"), !base.hasSuffix("_cda.xml"), parts.count >= 2 else { return false }
        return parts[parts.count - 2] == "apple_health_export"
    }
}

final class HealthXMLDelegate: NSObject, XMLParserDelegate {

    let retainRawSamples: Bool

    init(retainRawSamples: Bool = true) {
        self.retainRawSamples = retainRawSamples
        super.init()
    }

    private(set) var samples: [HealthSample] = []
    private(set) var workouts: [HealthWorkout] = []
    private(set) var sleepIntervals: [SleepStageInterval] = []
    private(set) var countsByType: [String: Int] = [:]
    private(set) var parseError: Error?

    private var dailyAcc = AppleDailySampleAccumulator()

    private var anyRecordSeen = false

    private var earliestDate: Date?
    private var latestDate: Date?

    private var sampleCount = 0

    private var stack: [String] = []

    private var correlationDepth = 0

    private var pendingWorkout: HealthWorkout?

    private var seenSampleKeys: Set<Int> = []

    static func hash64(_ s: String) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for u in s.utf16 {
            h = (h ^ UInt64(u)) &* 0x100000001b3
        }
        return Int(bitPattern: UInt(h))
    }

    var hasAnyRecord: Bool {
        anyRecordSeen || !workouts.isEmpty || !sleepIntervals.isEmpty
    }

    private let dateParser = HealthDateParser()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        let parentIsCorrelation = (stack.last == "Correlation")
        stack.append(elementName)

        autoreleasepool {
            switch elementName {
            case "Correlation":
                correlationDepth += 1

            case "Record":

                if parentIsCorrelation || correlationDepth > 0 {
                    return
                }
                handleRecord(attributeDict)

            case "Workout":
                handleWorkout(attributeDict)

            case "WorkoutStatistics":

                handleWorkoutStatistics(attributeDict)

            default:
                break
            }
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "Correlation", correlationDepth > 0 {
            correlationDepth -= 1
        }
        if elementName == "Workout" {

            finishWorkout()
        }
        if stack.last == elementName {
            stack.removeLast()
        }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {

        let ns = parseError as NSError
        if ns.domain == XMLParser.errorDomain {

            if ns.code == XMLParser.ErrorCode.prematureDocumentEndError.rawValue,
               !anyRecordSeen, workouts.isEmpty, sleepIntervals.isEmpty {
                self.parseError = parseError
                return
            }
        }
        self.parseError = parseError
    }

    private func handleRecord(_ attrs: [String: String]) {
        guard let rawType = attrs["type"] else { return }
        let type = Self.stripPrefix(rawType)
        guard AppleHealthImporter.relevantTypes.contains(type) else { return }

        guard
            let startStr = attrs["startDate"],
            let endStr = attrs["endDate"],
            let (start, _) = dateParser.parse(startStr),
            let (end, endOffset) = dateParser.parse(endStr)
        else { return }

        let source = attrs["sourceName"]
        let unit = attrs["unit"]
        let rawValue = attrs["value"]

        if type == "SleepAnalysis" {

            let stage = SleepStage.from(rawValue: rawValue ?? "")
            let interval = SleepStageInterval(
                stage: stage,
                start: start,
                end: end,
                tzOffsetMin: endOffset,
                sourceName: source
            )
            sleepIntervals.append(interval)
            countsByType[type, default: 0] += 1
            anyRecordSeen = true

            if earliestDate == nil || start < earliestDate! { earliestDate = start }
            if latestDate == nil || start > latestDate! { latestDate = start }

            appendSample(
                type: type,
                value: nil,
                valueString: rawValue,
                unit: unit,
                start: start,
                end: end,
                tzOffsetMin: endOffset,
                sourceName: source
            )
            return
        }

        var numeric = rawValue.flatMap { Double($0) }

        if type == "OxygenSaturation", let v = numeric {
            numeric = v * 100.0
        }

        appendSample(
            type: type,
            value: numeric,
            valueString: rawValue,
            unit: unit,
            start: start,
            end: end,
            tzOffsetMin: endOffset,
            sourceName: source
        )
        countsByType[type, default: 0] += 1
    }

    private func appendSample(
        type: String,
        value: Double?,
        valueString: String?,
        unit: String?,
        start: Date,
        end: Date,
        tzOffsetMin: Int,
        sourceName: String?
    ) {
        let sample = HealthSample(
            type: type,
            value: value,
            valueString: valueString,
            unit: unit,
            start: start,
            end: end,
            tzOffsetMin: tzOffsetMin,
            sourceName: sourceName
        )

        if seenSampleKeys.insert(Self.hash64(sample.dedupeKey)).inserted {

            dailyAcc.add(sample)
            anyRecordSeen = true
            sampleCount += 1

            if earliestDate == nil || start < earliestDate! { earliestDate = start }
            if latestDate == nil || start > latestDate! { latestDate = start }

            if retainRawSamples {
                samples.append(sample)
            }
        }
    }

    private func handleWorkout(_ attrs: [String: String]) {
        guard
            let startStr = attrs["startDate"],
            let endStr = attrs["endDate"],
            let (start, _) = dateParser.parse(startStr),
            let (end, endOffset) = dateParser.parse(endStr)
        else { return }

        let rawActivity = attrs["workoutActivityType"] ?? "Unknown"
        let activity = Self.stripPrefix(rawActivity)

        var durationS: Double?
        if let dStr = attrs["duration"], let d = Double(dStr) {

            let unit = (attrs["durationUnit"] ?? "min").lowercased()
            switch unit {
            case "min": durationS = d * 60.0
            case "sec", "s": durationS = d
            case "hr", "h": durationS = d * 3600.0
            default: durationS = d * 60.0
            }
        }

        let distanceM = attrs["totalDistance"].flatMap { Double($0) }
            .map { Self.distanceMeters($0, unit: attrs["totalDistanceUnit"]) }
        let energyKcal = attrs["totalEnergyBurned"].flatMap { Double($0) }

        pendingWorkout = HealthWorkout(
            activityType: activity,
            durationS: durationS,
            distanceM: distanceM,
            energyKcal: energyKcal,
            start: start,
            end: end,
            tzOffsetMin: endOffset,
            sourceName: attrs["sourceName"]
        )
    }

    private func handleWorkoutStatistics(_ attrs: [String: String]) {
        guard var workout = pendingWorkout, let rawType = attrs["type"] else { return }
        let type = Self.stripPrefix(rawType)
        switch type {
        case "ActiveEnergyBurned":
            if workout.energyKcal == nil { workout.energyKcal = attrs["sum"].flatMap { Double($0) } }
        case "HeartRate":
            if workout.avgHr == nil { workout.avgHr = attrs["average"].flatMap { Double($0) } }
            if workout.maxHr == nil { workout.maxHr = attrs["maximum"].flatMap { Double($0) } }
        default:
            if type.hasPrefix("Distance"), workout.distanceM == nil {
                workout.distanceM = attrs["sum"].flatMap { Double($0) }
                    .map { Self.distanceMeters($0, unit: attrs["unit"]) }
            }
        }
        pendingWorkout = workout
    }

    private func finishWorkout() {
        guard let workout = pendingWorkout else { return }
        pendingWorkout = nil
        workouts.append(workout)
        countsByType["Workout", default: 0] += 1
        anyRecordSeen = true

        if earliestDate == nil || workout.start < earliestDate! { earliestDate = workout.start }
        if latestDate == nil || workout.start > latestDate! { latestDate = workout.start }
    }

    static func distanceMeters(_ value: Double, unit: String?) -> Double {
        switch (unit ?? "km").lowercased() {
        case "km": return value * 1000.0
        case "mi": return value * 1609.344
        case "m":  return value
        default:   return value * 1000.0
        }
    }

    func makeResult(extraSkippedSpans: Int = 0) -> AppleHealthImportResult {

        let summary = ImportSummary(
            sourceKind: .appleHealth,
            recordCount: sampleCount + workouts.count,
            earliest: earliestDate,
            latest: latestDate,
            countsByCategory: countsByType,
            skippedSpans: extraSkippedSpans
        )
        return AppleHealthImportResult(
            samples: samples,
            workouts: workouts,
            sleepIntervals: sleepIntervals,
            summary: summary,
            sampleDailies: dailyAcc.finish()
        )
    }

    static func stripPrefix(_ raw: String) -> String {
        let prefixes = [
            "HKQuantityTypeIdentifier",
            "HKCategoryTypeIdentifier",
            "HKDataTypeIdentifier",
            "HKWorkoutActivityType",
        ]
        for p in prefixes where raw.hasPrefix(p) {
            return String(raw.dropFirst(p.count))
        }
        return raw
    }
}

final class HealthDateParser {
    private let formatter: DateFormatter

    init() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        self.formatter = f
    }

    func parse(_ raw: String) -> (Date, Int)? {
        guard let date = formatter.date(from: raw) else {

            return parseFallback(raw)
        }
        return (date, Self.offsetMinutes(from: raw))
    }

    private func parseFallback(_ raw: String) -> (Date, Int)? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: raw) {
            return (d, Self.offsetMinutes(from: raw))
        }
        return nil
    }

    static func offsetMinutes(from raw: String) -> Int {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("Z") || trimmed.hasSuffix("z") { return 0 }

        let tail = String(trimmed.suffix(6))
        guard let signRange = tail.range(of: "[+-]", options: .regularExpression) else {
            return 0
        }
        let offStr = String(tail[signRange.lowerBound...])
        let sign = offStr.hasPrefix("-") ? -1 : 1
        let digits = offStr.dropFirst().filter { $0.isNumber }
        guard digits.count >= 2 else { return 0 }
        let s = String(digits)
        var hours = 0, minutes = 0
        if s.count >= 4 {
            hours = Int(s.prefix(2)) ?? 0
            minutes = Int(s.dropFirst(2).prefix(2)) ?? 0
        } else {
            hours = Int(s.prefix(2)) ?? 0
        }
        return sign * (hours * 60 + minutes)
    }
}

final class SanitizingInputStream: InputStream {

    private let source: InputStream

    private var carry: [UInt8] = []

    private var outBuffer: [UInt8] = []
    private var outOffset = 0
    private var sourceEOF = false
    private var sourceError: Error?

    private(set) var scrubbedRunCount = 0

    private var inScrubRun = false

    private let chunkSize: Int

    init(source: InputStream, chunkSize: Int = 1 << 16) {
        self.source = source
        self.chunkSize = max(chunkSize, 8)

        super.init(data: Data())
    }

    override func open() { source.open() }
    override func close() { source.close() }

    override var streamError: Error? { sourceError }
    override var streamStatus: Stream.Status {
        if sourceError != nil { return .error }
        if sourceEOF && outOffset >= outBuffer.count { return .atEnd }
        return source.streamStatus
    }

    override var hasBytesAvailable: Bool {
        outOffset < outBuffer.count || !sourceEOF
    }

    override func read(_ buffer: UnsafeMutablePointer<UInt8>, maxLength len: Int) -> Int {
        guard len > 0 else { return 0 }

        while outOffset >= outBuffer.count {
            if sourceEOF {

                if !carry.isEmpty {
                    flushCarryAtEOF()
                    if outOffset < outBuffer.count { break }
                }
                return 0
            }
            if let err = sourceError { _ = err; return -1 }
            refill()
        }
        let available = outBuffer.count - outOffset
        let n = min(len, available)
        outBuffer.withUnsafeBufferPointer { src in
            buffer.update(from: src.baseAddress! + outOffset, count: n)
        }
        outOffset += n
        if outOffset >= outBuffer.count {
            outBuffer.removeAll(keepingCapacity: true)
            outOffset = 0
        }
        return n
    }

    override func getBuffer(
        _ buffer: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>,
        length len: UnsafeMutablePointer<Int>
    ) -> Bool {

        return false
    }

    private func refill() {
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        let n = chunk.withUnsafeMutableBufferPointer { ptr -> Int in
            source.read(ptr.baseAddress!, maxLength: chunkSize)
        }
        if n < 0 {
            sourceError = source.streamError
                ?? NSError(domain: "SanitizingInputStream", code: -1)
            return
        }
        if n == 0 {
            sourceEOF = true
            return
        }
        carry.append(contentsOf: chunk[0..<n])

        scrub(holdIncompleteTail: true)
    }

    private func flushCarryAtEOF() {
        scrub(holdIncompleteTail: false)
    }

    private func scrub(holdIncompleteTail: Bool) {
        var i = 0
        let bytes = carry
        let count = bytes.count
        outBuffer.reserveCapacity(outBuffer.count + count)

        while i < count {
            let b = bytes[i]

            if b < 0x80 {
                if b >= 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {

                    outBuffer.append(b)
                    inScrubRun = false
                } else {

                    noteScrub()
                }
                i += 1
                continue
            }

            let seqLen: Int
            if b & 0xE0 == 0xC0 { seqLen = 2 }
            else if b & 0xF0 == 0xE0 { seqLen = 3 }
            else if b & 0xF8 == 0xF0 { seqLen = 4 }
            else { seqLen = 0 }

            if seqLen == 0 {
                emitReplacement()
                i += 1
                continue
            }

            if i + seqLen > count {
                if holdIncompleteTail {

                    break
                } else {

                    emitReplacement()
                    i += 1
                    continue
                }
            }

            if isValidUTF8Sequence(bytes, start: i, length: seqLen) {
                for k in 0..<seqLen { outBuffer.append(bytes[i + k]) }
                inScrubRun = false
                i += seqLen
            } else {

                emitReplacement()
                i += 1
            }
        }

        if i >= count {
            carry.removeAll(keepingCapacity: true)
        } else {
            carry = Array(bytes[i..<count])
        }
    }

    private func emitReplacement() {
        outBuffer.append(contentsOf: [0xEF, 0xBF, 0xBD])

        noteScrub()
    }

    private func noteScrub() {
        if !inScrubRun {
            scrubbedRunCount += 1
            inScrubRun = true
        }
    }

    private func isValidUTF8Sequence(_ bytes: [UInt8], start: Int, length: Int) -> Bool {
        let b0 = bytes[start]
        switch length {
        case 2:

            guard b0 >= 0xC2 else { return false }
            return isCont(bytes[start + 1])
        case 3:
            let b1 = bytes[start + 1]
            guard isCont(bytes[start + 2]) else { return false }
            switch b0 {
            case 0xE0: return b1 >= 0xA0 && b1 <= 0xBF
            case 0xED: return b1 >= 0x80 && b1 <= 0x9F
            default:   return isCont(b1)
            }
        case 4:
            let b1 = bytes[start + 1]
            guard isCont(bytes[start + 2]), isCont(bytes[start + 3]) else { return false }
            switch b0 {
            case 0xF0: return b1 >= 0x90 && b1 <= 0xBF
            case 0xF4: return b1 >= 0x80 && b1 <= 0x8F
            case 0xF1...0xF3: return isCont(b1)
            default: return false
            }
        default:
            return false
        }
    }

    @inline(__always)
    private func isCont(_ b: UInt8) -> Bool { b & 0xC0 == 0x80 }
}
