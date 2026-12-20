import Foundation
import WhoopProtocol
func check(_ ok: Bool, _ title: String) {
    precondition(ok, title)
    print("PASS", title)
}
let rows = (0..<1800).map { RRInterval(ts: $0, rrMs: $0 % 2 == 0 ? 980 : 1020) }
func run(_ data: [RRInterval]) -> RhinoNight.Result {
    RhinoNight.analyze(data, spans: [(0,1800)])
}
check(run(rows).value == 40, "40 ms RMSSD")
check(run([]).value == nil, "empty")
check(run(Array(rows.prefix(20))).accepted == 0, "20 beats")
check(run(rows.filter { !(100...102).contains($0.ts) }).accepted == 5, "4 second gap")
check(run(rows.filter { ($0.ts / 300) % 2 == 0 }).value == 40, "50 percent distributed")
check(run(Array(rows.prefix(900))).value == nil, "first half only")
check(run(Array(rows.suffix(900))).value == nil, "last half only")
check(run(rows.filter { $0.ts < 600 || $0.ts >= 1200 }).value == nil, "middle third missing")
check(run(Array(rows.prefix(800))).value == nil, "below 50 percent")
check(RhinoNight.analyze(rows, spans: [(0,600)]).value == nil, "minimum 3")
check(RhinoNight.analyze(rows, spans: [(0,1199)]).eligible == 3, "partial tail")
check(RhinoNight.analyze(rows, spans: [(0,1800)]) { $0 < 900 }.accepted == 3, "stage selection")
check(run(rows.flatMap { [$0,$0] }).accepted == 0, "duplicate packets")
check(run(rows.map { RRInterval(ts:$0.ts, rrMs:$0.ts % 8 == 0 ? 50 : 1000) }).accepted == 0, "artifacts")
check(RhinoNight.analyze(rows, spans: [(0,1200),(600,1800)]).eligible == 6, "overlap")
for d in [0,1,2,3,4,10,30] {
    var stream:[RRInterval] = []
    for t in 0..<1800 {
        if t % 300 >= 150 && t % 300 < 150+d {continue}
        stream.append(RRInterval(ts:t, rrMs:t%2==0 ? 980 : 1020))
    }
    let r = run(stream)
    print("Gap", d,"valid",r.accepted,"of",r.eligible, "RMSSD",r.value as Any)
}
let shifted = rows.map {RRInterval(ts: $0.ts, rrMs: $0.ts < 900 ? $0.rrMs : ($0.ts%2==0 ? 960 : 1040))}
print("complete", run(shifted).value as Any, "first half",run(Array(shifted.prefix(900))).value as Any,"last half",run(Array(shifted.suffix(900))).value as Any)
