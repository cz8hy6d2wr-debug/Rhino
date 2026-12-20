import SwiftUI
import StrandAnalytics

enum NoopBloodAge {
    enum Result: Equatable {

        case ready(years: Double, realAge: Double, tested: Date)

        case missing([String])

        case noProfile
    }

    static let keys = ["albumin", "creatinine", "fasting_glucose", "crp", "lymphocytes_pct", "mcv", "rdw", "alp", "wbc"]

    static let sameTestDays = 90.0

    static let staleDays = 183.0

    struct Test: Equatable {
        let date: Date
        let values: [String: Double]
        let years: Double
        let realAge: Double
    }

    @MainActor
    private static func values(states: [String: NoopLabMarkerState], asOf day: Date) -> [String: Double] {
        var values: [String: Double] = [:]
        for key in keys {
            guard let reading = states[key]?.history.last(where: { r in
                guard let date = r.chartDate else { return false }
                return date <= day && day.timeIntervalSince(date) <= sameTestDays * 86_400
            }) else { continue }
            values[key] = convert(key: key, value: reading.value, unit: reading.unit)
        }
        return values
    }

    static func inputs(_ v: [String: Double], age: Double) -> PhenoAge.Inputs? {
        guard let albumin = v["albumin"], let creatinine = v["creatinine"], let glucose = v["fasting_glucose"],
              let crp = v["crp"], let lymph = v["lymphocytes_pct"], let mcv = v["mcv"], let rdw = v["rdw"],
              let alp = v["alp"], let wbc = v["wbc"] else { return nil }
        return .init(albuminGL: albumin, creatinineUmolL: creatinine, glucoseMmolL: glucose, crpMgDL: crp,
                     lymphocytePct: lymph, mcvFL: mcv, rdwPct: rdw, alkalinePhosphataseUL: alp,
                     wbcThousandPerUL: wbc, ageYears: age)
    }

    private static func realAge(at date: Date, dateOfBirth: Date) -> Double {
        date.timeIntervalSince(dateOfBirth) / (365.2425 * 86_400)
    }

    private static var profileConfirmed: Bool { UserDefaults.standard.bool(forKey: "noop.energy.profileConfirmed") }

    @MainActor
    static func history(states: [String: NoopLabMarkerState], dateOfBirth: Date?) -> [Test] {
        guard let dateOfBirth, profileConfirmed else { return [] }
        let days = Set(keys.flatMap { states[$0]?.history.compactMap(\.chartDate) ?? [] }).sorted()
        var tests: [Test] = []
        for day in days {
            let v = values(states: states, asOf: day)
            let age = realAge(at: day, dateOfBirth: dateOfBirth)
            guard age > 0, let input = inputs(v, age: age), let years = PhenoAge.years(input) else { continue }

            if let last = tests.last, last.values == v { continue }
            tests.append(Test(date: day, values: v, years: years, realAge: age))
        }
        return tests
    }

    @MainActor
    static func compute(states: [String: NoopLabMarkerState], dateOfBirth: Date?) -> Result {
        let latest = keys.compactMap { key in states[key]?.latest?.chartDate }
        guard let newest = latest.max() else { return .missing(keys.map(name)) }
        let v = values(states: states, asOf: newest)
        let missing = keys.filter { v[$0] == nil }
        guard missing.isEmpty else { return .missing(missing.map(name)) }
        guard let dateOfBirth, profileConfirmed else { return .noProfile }
        let age = realAge(at: newest, dateOfBirth: dateOfBirth)
        guard age > 0, let input = inputs(v, age: age), let years = PhenoAge.years(input) else { return .missing([]) }
        return .ready(years: years, realAge: age, tested: newest)
    }

    @MainActor
    static func drivers(from old: Test, to new: Test) -> [(name: String, years: Double)] {
        guard let base = inputs(old.values, age: old.realAge).flatMap(PhenoAge.years) else { return [] }
        return keys.compactMap { key -> (String, Double)? in
            var v = old.values
            v[key] = new.values[key]
            guard let moved = inputs(v, age: old.realAge).flatMap(PhenoAge.years) else { return nil }
            return (name(key), moved - base)
        }
        .filter { abs($0.1) >= 0.05 }
        .sorted { abs($0.1) > abs($1.1) }
    }

    @MainActor static func name(_ key: String) -> String { NoopLabBook.name(for: key) }

    static func convert(key: String, value v: Double, unit raw: String) -> Double? {
        let unit = raw.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "μ", with: "µ")
        switch key {
        case "albumin":
            if unit.contains("g/dl") { return v * 10 }
            if unit.contains("g/l") { return v }
            return v < 10 ? v * 10 : v
        case "creatinine":
            if unit.contains("mg/dl") { return v * 88.4 }
            if unit.contains("mol/l") { return v }
            return v < 20 ? v * 88.4 : v
        case "fasting_glucose":
            if unit.contains("mg/dl") { return v / 18 }
            if unit.contains("mmol/l") { return v }
            return v > 30 ? v / 18 : v
        case "crp":
            if unit.contains("mg/dl") { return v }
            if unit.contains("mg/l") { return v / 10 }
            return v / 10
        case "wbc":

            return v > 100 ? v / 1000 : v
        default:
            return v
        }
    }
}

extension NoopMetric {

    @MainActor
    static func bloodAge(_ tests: [NoopBloodAge.Test]) -> NoopMetric? {
        guard let latest = tests.last else { return nil }
        let points = tests.map { test in
            NoopMetricPoint(date: test.date, value: test.years,
                            source: String(localized: "real age \(test.realAge.formatted(.number.precision(.fractionLength(1))))"))
        }
        let age = latest.realAge
        let values = tests.map(\.years) + [age]
        let low = (values.min() ?? age) - 6, high = (values.max() ?? age) + 6
        var about = [String(localized: "Blood age is Levine's PhenoAge (2018): nine routine blood markers and your age, weighted by how strongly each predicted mortality in about 10,000 adults followed for over 20 years. Under your real age means your blood looks like that of younger people.")]
        if tests.count >= 2 {
            let moved = NoopBloodAge.drivers(from: tests[tests.count - 2], to: latest).prefix(3)
            if !moved.isEmpty {
                let list = moved.map { m in
                    String(localized: "\(m.name) \(m.years > 0 ? "+" : "−")\(abs(m.years).formatted(.number.precision(.fractionLength(1)))) years")
                }.formatted(.list(type: .and))
                about.append(String(localized: "Since your last test, what moved it most: \(list)."))
            }
        }
        about.append(String(localized: "It is a statistical estimate, not a diagnosis."))
        var metric = NoopMetric(id: "lab.bloodage", title: String(localized: "Blood age"), short: String(localized: "Blood age"),
                                unit: String(localized: "years"), decimals: 1, higherIsBetter: false,
                                zones: [.init(label: String(localized: "Younger"), range: -1e9..<age, color: NoopHTMLColor.green),
                                        .init(label: String(localized: "Older"), range: age..<1e9, color: NoopHTMLColor.warm)],
                                scale: low...high,
                                about: about.joined(separator: "\n\n"), value: { _ in nil },
                                zoneCaption: String(localized: "Against your real age on the day of your latest test"),
                                points: { points })
        metric.ranges = NoopMetricRange.lab
        return metric
    }
}

struct NoopBloodAgeCard: View {
    let result: NoopBloodAge.Result

    var tests: [NoopBloodAge.Test] = []

    var addResults: (() -> Void)? = nil

    var bare = false
    @Environment(Repository.self) private var repo
    @State private var sheetOpen = false

    var body: some View {
        Group {
            if bare { content } else { NoopHTMLCard(radius: 24, padding: 16) { content } }
        }
        .contentShape(Rectangle())
        .onTapGesture { if NoopMetric.bloodAge(tests) != nil { sheetOpen = true } }
        .sheet(isPresented: $sheetOpen) {
            if let metric = NoopMetric.bloodAge(tests) {
                NoopMetricSheet(metrics: [metric], selectedID: metric.id)
                    .environment(repo)
                    .noopSheet()
            }
        }
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 10) {
                if !bare { NoopSectionLabel("Blood age", color: NoopHTMLColor.warm) }
                switch result {
                case let .ready(years, realAge, tested):
                    let gap = realAge - years
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(years.formatted(.number.precision(.fractionLength(1))))
                            .font(NoopHTMLFont.outfit200(54)).tracking(-2.2).monospacedDigit()
                        Text("years").font(NoopHTMLFont.sans(13)).foregroundStyle(NoopHTMLColor.copy)
                    }
                    Text(abs(gap) < 0.5 ? String(localized: "About your real age on the day of the test.")
                         : gap > 0 ? String(localized: "\(abs(gap).formatted(.number.precision(.fractionLength(1)))) years younger than your real age on the day of the test.")
                         : String(localized: "\(abs(gap).formatted(.number.precision(.fractionLength(1)))) years older than your real age on the day of the test."))
                        .font(NoopHTMLFont.sans(13.5, weight: .medium))
                        .foregroundStyle(gap >= -0.5 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                        .fixedSize(horizontal: false, vertical: true)
                    if tests.count >= 2 {
                        let previous = tests[tests.count - 2]
                        let change = years - previous.years
                        Text(abs(change) < 0.05
                             ? String(localized: "The same as at your test of \(previous.date.formatted(.dateTime.day().month(.wide).year())).")
                             : String(localized: "\(abs(change).formatted(.number.precision(.fractionLength(1)))) years \(change < 0 ? String(localized: "younger") : String(localized: "older")) than at your test of \(previous.date.formatted(.dateTime.day().month(.wide).year())), when it was \(previous.years.formatted(.number.precision(.fractionLength(1)))).")
                        )
                            .font(NoopHTMLFont.sans(12.5)).foregroundStyle(change <= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let days = Date().timeIntervalSince(tested) / 86_400
                    Text(days > NoopBloodAge.staleDays
                         ? String(localized: "From your test of \(tested.formatted(.dateTime.day().month(.wide).year())). That is over six months ago; a new test keeps it current.")
                         : String(localized: "From your test of \(tested.formatted(.dateTime.day().month(.wide).year())), nine markers and your age, after Levine's PhenoAge (2018)."))
                        .font(NoopHTMLFont.sans(11.5)).foregroundStyle(NoopHTMLColor.copy).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                case let .missing(names):
                    Text("Blood age needs nine markers from one test.")
                        .font(NoopHTMLFont.sans(13.5, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    if !names.isEmpty {
                        Text("Still needed: \(names.formatted(.list(type: .and))). A standard blood count and chemistry panel has them all.")
                            .font(NoopHTMLFont.sans(12)).foregroundStyle(NoopHTMLColor.copy).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let addResults {
                        Button("Add results", action: addResults).buttonStyle(NoopGoalWarmButtonStyle())
                    }
                case .noProfile:
                    Text("Confirm your date of birth in your profile, and Blood age is worked out from your results.")
                        .font(NoopHTMLFont.sans(12.5)).foregroundStyle(NoopHTMLColor.copy).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
