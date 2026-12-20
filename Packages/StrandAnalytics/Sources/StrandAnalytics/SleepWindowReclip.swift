import Foundation

public enum SleepWindowReclip {

    public static func reclip(stagesJSON: String?, sessionStart: Int, oldEnd: Int,
                              newStart: Int, newEnd: Int) -> String? {
        guard let stagesJSON, let data = stagesJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        if let arr = obj as? [[String: Any]] {
            return reclipSegments(arr, newStart: newStart, newEnd: newEnd)
        }
        if let dict = obj as? [String: Any] {
            return reclipMinutes(dict, deltaSeconds: (newEnd - newStart) - (oldEnd - sessionStart))
        }
        return nil
    }

    private static func reclipSegments(_ arr: [[String: Any]], newStart: Int, newEnd: Int) -> String? {
        var out: [[String: Any]] = []
        var maxEnd = newStart
        for seg in arr {
            guard let start = (seg["start"] as? NSNumber)?.intValue,
                  let end = (seg["end"] as? NSNumber)?.intValue,
                  let stage = seg["stage"] as? String,
                  start >= 0, end > start, !stage.isEmpty else { continue }
            if start >= newEnd { continue }
            if end <= newStart { continue }
            let clippedStart = max(start, newStart)
            let clippedEnd = min(end, newEnd)
            out.append(["start": clippedStart, "end": clippedEnd, "stage": stage])
            maxEnd = max(maxEnd, clippedEnd)
        }
        if newEnd > maxEnd, maxEnd >= newStart {
            out.append(["start": maxEnd, "end": newEnd, "stage": "wake"])
        }

        if out.isEmpty, newEnd > newStart {
            out.append(["start": newStart, "end": newEnd, "stage": "wake"])
        }
        guard !out.isEmpty, let d = try? JSONSerialization.data(withJSONObject: out) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func reclipMinutes(_ dict: [String: Any], deltaSeconds: Int) -> String? {
        func val(_ k: String) -> Double { (dict[k] as? NSNumber)?.doubleValue ?? 0 }
        var awake = val("awake"), light = val("light"), deep = val("deep"), rem = val("rem")
        let deltaMin = Double(deltaSeconds) / 60.0
        if deltaMin >= 0 {
            awake += deltaMin
        } else {
            var trim = -deltaMin
            func cut(_ v: Double) -> Double { let c = min(v, max(trim, 0)); trim -= c; return v - c }
            awake = cut(awake); light = cut(light); rem = cut(rem); deep = cut(deep)
        }
        let out: [String: Double] = ["awake": awake, "light": light, "deep": deep, "rem": rem]
        guard out.values.reduce(0, +) > 0,
              let d = try? JSONSerialization.data(withJSONObject: out) else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
