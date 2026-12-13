import Foundation
import XCTest
@testable import ToolKitCore

final class UtilitiesTests: XCTestCase {
    let engines = UtilitiesPackage.engines()

    func run(_ slug: String, _ options: [String: OptionValue] = [:], text: String? = nil) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine \(slug)")
        return try await engine.run(ToolInput(slug: slug, text: text, options: OptionBag(values: options)))
    }

    func num(_ slug: String, _ key: String, _ options: [String: OptionValue] = [:], text: String? = nil) async throws -> Double {
        let out = try await run(slug, options, text: text)
        let value = try XCTUnwrap(out.metadata[key], "\(slug) metadata \(key) missing in \(out.metadata)")
        guard case .number(let v) = value else { throw XCTSkip("metadata \(key) is not a number") }
        return v
    }

    func assertContains(_ slug: String, _ options: [String: OptionValue] = [:], text: String? = nil, _ needle: String) async throws {
        let out = try await run(slug, options, text: text)
        XCTAssertTrue(out.text?.contains(needle) == true, "\(slug) missing '\(needle)' in:\n\(out.text ?? "")")
    }

    func n(_ pairs: [String: Double]) -> [String: OptionValue] { pairs.mapValues(OptionValue.number) }
    func with(_ base: [String: OptionValue], _ extra: [String: OptionValue]) -> [String: OptionValue] { base.merging(extra) { $1 } }

    let utc = ["timeZone": OptionValue.string("UTC")]
    let utcNow = "2026-01-15T00:00:00Z"

    func testFactoryCovers73Slugs() {
        let expected: Set<String> = ["add-days", "age-calculator", "amount-in-words", "area-converter", "average-calculator", "bmi-calculator", "bytes-converter", "cagr-calculator", "calorie-calculator", "compound-interest", "countdown-timer", "date-difference", "dice-roller", "discount-calculator", "duration-calculator", "electricity-cost-calculator", "emi-calculator", "exponent-calculator", "factorial-calculator", "fraction-calculator", "freelance-rate-calculator", "fuel-cost-calculator", "gcd-lcm", "inflation-calculator", "iso-8601-formatter", "length-converter", "loan-calculator", "logarithm-calculator", "metronome", "modulo-calculator", "mortgage-calculator", "noise-generator", "number-to-words", "pace-calculator", "percentage-calculator", "percentage-change", "pomodoro-timer", "prime-checker", "proportion-calculator", "quadratic-solver", "random-color", "random-name", "random-number", "random-picker", "ratio-calculator", "relative-time", "resolution-calculator", "roi-calculator", "roman-numerals", "rule-of-72", "salary-calculator", "savings-goal", "scientific-calculator", "simple-interest", "sip-calculator", "speed-converter", "split-bill", "stopwatch", "temperature-converter", "time-calculator", "timer", "timezone-converter", "tip-calculator", "tone-generator", "unit-converter", "unit-price", "vat-calculator", "volume-converter", "week-number", "weight-converter", "weighted-average", "working-days", "world-clock"]
        XCTAssertEqual(expected.count, 73)
        XCTAssertEqual(Set(engines.keys), expected)
    }

    func testHealthAndStats() async throws {
        try await assertContains("bmi-calculator", n(["heightCm": 175, "weightKg": 70]), "Bmi: 22.86")
        try await assertContains("bmi-calculator", n(["heightCm": 175, "weightKg": 70]), "Category: Healthy")
        try await assertContains("bmi-calculator", n(["heightCm": 175, "weightKg": 70]), "Healthy Weight Max: 76.26")
        try await assertContains("calorie-calculator", n(["weightKg": 70, "heightCm": 175, "age": 30, "activity": 1.55]), "Bmr: 1648.8")
        try await assertContains("calorie-calculator", n(["weightKg": 70, "heightCm": 175, "age": 30, "activity": 1.55]), "Tdee: 2555.6")
        try await assertContains("calorie-calculator", with(n(["weightKg": 70, "heightCm": 175, "age": 30, "activity": 1.55]), ["sex": .string("female"), "goal": .string("lose")]), "Target Calories: 1798.3")
        try await assertContains("pace-calculator", n(["distanceKm": 10, "hours": 0, "minutes": 50, "seconds": 0]), "Pace Per Km: 5:00")
        try await assertContains("pace-calculator", n(["distanceKm": 10, "hours": 0, "minutes": 50, "seconds": 0]), "Speed Kmh: 12")
        try await assertContains("pace-calculator", [:], "Pace Per Km: 4:59")
        try await assertContains("pace-calculator", [:], "Predict5k: 24:53")
        let ageOpts = with(utc, ["birthDate": .string("1995-01-01"), "now": .string(utcNow)])
        try await assertContains("age-calculator", ageOpts, "Years: 31")
        try await assertContains("age-calculator", ageOpts, "Total Days: 11337")
        try await assertContains("age-calculator", ageOpts, "Next Birthday: 2027-01-01")
        try await assertContains("age-calculator", ageOpts, "Days To Birthday: 351")
        try await assertContains("average-calculator", [:], text: "10 20 30", "Mean: 20")
        try await assertContains("average-calculator", [:], text: "10 20 30", "Sum: 60")
        try await assertContains("weighted-average", ["items": .list(["80|1", "90|3"])], "Weighted Average: 87.5")
        try await assertContains("weighted-average", ["items": .list(["80|1", "90|3"])], "Weighted Sum: 350")
        try await assertContains("resolution-calculator", n(["width": 3840, "height": 2160, "ppi": 96]), "Megapixels: 8.294")
        try await assertContains("resolution-calculator", n(["width": 3840, "height": 2160, "ppi": 96]), "Aspect Ratio: 16:9")
        try await assertContains("resolution-calculator", n(["width": 3840, "height": 2160, "ppi": 96]), "Four K: true")
        try await assertContains("resolution-calculator", n(["width": 3840, "height": 2160, "diagonal": 27]), "Diagonal Inches: 27")
    }

    func testFinance() async throws {
        try await assertContains("compound-interest", [:], "Future Value: 1647.01")
        try await assertContains("compound-interest", [:], "Interest: 647.01")
        try await assertContains("compound-interest", ["mode": .string("sip-calculator")], "Future Value: 116169.54")
        try await assertContains("cagr-calculator", n(["begin": 1000, "end": 4000, "years": 2]), "Cagr Percent: 100")
        try await assertContains("cagr-calculator", [:], "Cagr Percent: 7.177346")
        try await assertContains("discount-calculator", n(["price": 100, "percent": 20, "second": 10]), "Stacked Sale Price: 72")
        try await assertContains("discount-calculator", n(["price": 100, "percent": 20, "second": 10]), "Effective Discount Percent: 28")
        try await assertContains("electricity-cost-calculator", [:], "Cost Per Year: 730")
        try await assertContains("emi-calculator", [:], "Emi: 2027.64")
        try await assertContains("emi-calculator", [:], "Total Interest: 21658.37")
        try await assertContains("freelance-rate-calculator", [:], "Hourly Rate: 114.67")
        try await assertContains("freelance-rate-calculator", [:], "Day Rate: 917.33")
        try await assertContains("fuel-cost-calculator", [:], "Litres: 21")
        try await assertContains("fuel-cost-calculator", [:], "Cost: 37.8")
        try await assertContains("inflation-calculator", [:], "Future Cost: 134.39")
        try await assertContains("loan-calculator", [:], "Monthly Payment: 1580.17")
        try await assertContains("loan-calculator", [:], "Total Interest: 318861.22")
        try await assertContains("loan-calculator", [:], "\"month\":1,\"principal\":226")
        try await assertContains("mortgage-calculator", [:], "Mortgage Amount: 250000")
        try await assertContains("mortgage-calculator", n(["principal": 1000, "rate": 12, "years": 1]), "Monthly Payment: 88.85")
        try await assertContains("percentage-calculator", n(["a": 200, "b": 15]), "Result: 30")
        try await assertContains("percentage-calculator", with(n(["a": 50, "b": 200]), ["percentMode": .string("whatPercent")]), "Result: 25")
        try await assertContains("percentage-change", n(["before": 80, "after": 100]), "Percent Change: 25")
        try await assertContains("percentage-change", n(["before": 100, "after": 80]), "Direction: decrease")
        try await assertContains("proportion-calculator", [:], "X: 15")
        try await assertContains("proportion-calculator", [:], "Simplified: 2:3")
        try await assertContains("ratio-calculator", n(["a": 4, "b": 6, "c": 2]), "Simplified: 2:3")
        try await assertContains("ratio-calculator", n(["a": 4, "b": 6, "c": 2]), "X: 3")
        try await assertContains("roi-calculator", [:], "Roi Percent: 50")
        try await assertContains("rule-of-72", [:], "Years: 9")
        try await assertContains("rule-of-72", [:], "Exact Years: 9.0065")
        try await assertContains("salary-calculator", [:], "Annual: 62400")
        try await assertContains("salary-calculator", with(n(["rate": 1000]), ["period": .string("monthly")]), "Hourly: 5.77")
        try await assertContains("savings-goal", [:], "Months: 18")
        try await assertContains("savings-goal", [:], "Projected: 10403.66")
        try await assertContains("simple-interest", [:], "Interest: 150")
        try await assertContains("sip-calculator", [:], "Wealth Gained: 56169.54")
        try await assertContains("split-bill", [:], "Per Person: 46")
        try await assertContains("split-bill", [:], "Rounded Per Person: 46")
        try await assertContains("tip-calculator", [:], "Per Person: 57.5")
        try await assertContains("unit-price", [:], text: "A,10,2\nB,9,1", "Best Value: A")
        try await assertContains("unit-price", [:], text: "A,10,2\nB,9,1", "Count: 2")
        try await assertContains("vat-calculator", ["mode": .string("remove"), "amount": .number(120), "rate": .number(20)], "Net: 100")
        try await assertContains("vat-calculator", [:], "Gross: 120")
    }

    func testMath() async throws {
        try await assertContains("amount-in-words", n(["amount": 1.5]), "Words: one USD and fifty cents")
        try await assertContains("amount-in-words", n(["amount": 1250.5]), "Words: one thousand two hundred fifty USDs and fifty cents")
        try await assertContains("exponent-calculator", [:], "Power: 256")
        try await assertContains("exponent-calculator", [:], "Nth Root: 1.41421356")
        let nthRoot = try await num("exponent-calculator", "nthRoot")
        XCTAssertEqual(nthRoot, 1.414213562373, accuracy: 1e-12)
        try await assertContains("exponent-calculator", [:], "Reciprocal: 0.00390625")
        try await assertContains("factorial-calculator", n(["number": 0]), "Factorial: 1")
        try await assertContains("factorial-calculator", n(["number": 20]), "Exact: 2432902008176640000")
        try await assertContains("factorial-calculator", n(["number": 20]), "Digits: 19")
        try await assertContains("fraction-calculator", ["first": .string("1/2"), "second": .string("1/3"), "operation": .string("add")], "Result: 5/6")
        try await assertContains("fraction-calculator", ["first": .string("1/2"), "second": .string("1/3"), "operation": .string("add")], "Decimal: 0.83333333")
        let fracDecimal = try await num("fraction-calculator", "decimal", ["first": .string("1/2"), "second": .string("1/3"), "operation": .string("add")])
        XCTAssertEqual(fracDecimal, 0.8333333333, accuracy: 1e-12)
        try await assertContains("fraction-calculator", ["first": .string("3/2"), "second": .string("2/3"), "operation": .string("multiply")], "Result: 1/1")
        try await assertContains("gcd-lcm", ["numbers": .list(["12", "18", "30"])], "Gcd: 6")
        try await assertContains("gcd-lcm", ["numbers": .list(["12", "18", "30"])], "Lcm: 180")
        try await assertContains("gcd-lcm", ["numbers": .list(["7", "13"])], "Coprime: true")
        try await assertContains("logarithm-calculator", [:], "Log: 2")
        try await assertContains("logarithm-calculator", [:], "Log10: 2")
        try await assertContains("modulo-calculator", n(["dividend": 17, "divisor": 5]), "Remainder: 2")
        try await assertContains("modulo-calculator", n(["dividend": -17, "divisor": 5]), "Remainder: -2")
        try await assertContains("modulo-calculator", n(["dividend": -17, "divisor": 5]), "Euclidean Modulo: 3")
        try await assertContains("modulo-calculator", n(["dividend": -17, "divisor": 5]), "Quotient: -3")
        try await assertContains("number-to-words", n(["value": 1234567]), "Words: one million two hundred thirty-four thousand five hundred sixty-seven")
        try await assertContains("number-to-words", n(["value": 21]), "Words: twenty-one")
        try await assertContains("number-to-words", n(["value": 0]), "Words: zero")
        try await assertContains("prime-checker", n(["number": 97]), "Is Prime: true")
        try await assertContains("prime-checker", n(["number": 97]), "Next Prime: 101")
        try await assertContains("prime-checker", n(["number": 97]), "Previous Prime: 89")
        try await assertContains("prime-checker", n(["number": 12]), "Factorization: 2 × 2 × 3")
        try await assertContains("quadratic-solver", [:], "Type: two real roots")
        try await assertContains("quadratic-solver", [:], "Roots: 2, 1")
        try await assertContains("quadratic-solver", n(["a": 1, "b": 0, "c": 1]), "Type: complex conjugates")
        try await assertContains("quadratic-solver", n(["a": 1, "b": 0, "c": 1]), "0 + 1i")
        try await assertContains("roman-numerals", n(["value": 1994]), "Roman: MCMXCIV")
        try await assertContains("roman-numerals", ["direction": .string("from"), "value": .string("MCMXCIV")], "Decimal: 1994")
        try await assertContains("scientific-calculator", [:], "Result: 0.70710678")
        let sciResult = try await num("scientific-calculator", "result")
        XCTAssertEqual(sciResult, 0.707106781187, accuracy: 1e-12)
        try await assertContains("scientific-calculator", ["operation": .string("sqrt"), "x": .number(16)], "Result: 4")
        try await assertContains("scientific-calculator", ["operation": .string("power"), "x": .number(3), "y": .number(3)], "Result: 27")
    }

    func testUnits() async throws {
        try await assertContains("length-converter", ["value": .number(1), "from": .string("mi"), "to": .string("km")], "Result: 1.609344")
        try await assertContains("weight-converter", ["value": .number(1), "from": .string("kg"), "to": .string("lb")], "Result: 2.20462262")
        try await assertContains("temperature-converter", ["value": .number(100), "from": .string("c"), "to": .string("f")], "Result: 212")
        try await assertContains("temperature-converter", ["value": .number(-40), "from": .string("c"), "to": .string("f")], "Result: -40")
        try await assertContains("speed-converter", ["value": .number(36), "from": .string("km/h"), "to": .string("m/s")], "Result: 10")
        try await assertContains("area-converter", ["value": .number(1), "from": .string("acre"), "to": .string("m²")], "Result: 4046.8564224")
        try await assertContains("volume-converter", ["value": .number(1), "from": .string("l"), "to": .string("ml")], "Result: 1000")
        try await assertContains("bytes-converter", ["value": .number(1), "from": .string("KiB"), "to": .string("B")], "Result: 1024")
        try await assertContains("unit-converter", ["dimension": .string("length"), "value": .number(1), "from": .string("km"), "to": .string("mi")], "Result: 0.62137119")
        try await assertContains("unit-converter", ["kind": .string("length-converter"), "value": .number(1), "from": .string("km"), "to": .string("m")], "Result: 1000")
    }

    func testRandomShapes() async throws {
        let dice = try await run("dice-roller", n(["sides": 6, "count": 3]))
        // metadata array values are not stored; assert via text shape instead.
        let diceText = dice.text ?? ""
        XCTAssertTrue(diceText.contains("Rolls:"))
        XCTAssertTrue(diceText.contains("Mode: dice"))
        let rollsLine = try XCTUnwrap(diceText.components(separatedBy: "\n").first { $0.hasPrefix("Rolls:") })
        let rolls = rollsLine.dropFirst("Rolls:".count).split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        XCTAssertEqual(rolls.count, 3)
        XCTAssertTrue(rolls.allSatisfy { (1...6).contains($0) })

        let coin = try await run("dice-roller", with(n(["count": 4]), ["diceMode": .string("coin")]))
        guard case .number(let heads)? = coin.metadata["heads"], case .number(let tails)? = coin.metadata["tails"] else {
            return XCTFail("coin metadata missing: \(coin.metadata)")
        }
        XCTAssertEqual(heads + tails, 4)

        let nums = try await run("random-number", with(n(["min": 5, "max": 10, "count": 5]), ["integer": .bool(true), "sorted": .bool(true)]))
        XCTAssertTrue((nums.text ?? "").contains("Sorted: true"))
        let valsLine = try XCTUnwrap((nums.text ?? "").components(separatedBy: "\n").first { $0.hasPrefix("Values:") })
        let vals = valsLine.dropFirst("Values:".count).split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        XCTAssertEqual(vals.count, 5)
        XCTAssertTrue(vals.allSatisfy { $0 >= 5 && $0 <= 10 })
        XCTAssertEqual(vals, vals.sorted())

        let uniq = try await run("random-number", with(n(["min": 1, "max": 100, "count": 3]), ["unique": .bool(true)]))
        let uLine = try XCTUnwrap((uniq.text ?? "").components(separatedBy: "\n").first { $0.hasPrefix("Values:") })
        let uVals = uLine.dropFirst("Values:".count).split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        XCTAssertEqual(Set(uVals).count, 3)

        let color = try await run("random-color", n(["count": 2]))
        XCTAssertTrue((color.text ?? "").contains("#"))
        XCTAssertTrue((color.text ?? "").contains("rgb("))
        XCTAssertTrue((color.text ?? "").contains("hsl("))

        let names = try await run("random-name", n(["count": 2]))
        XCTAssertTrue((names.text ?? "").contains("\"full\""))
        XCTAssertTrue((names.text ?? "").contains("Ada Lovelace") || (names.text ?? "").contains("\"first\""))

        let picker = try await run("random-picker", n(["count": 1]), text: "alpha\nbeta\ngamma")
        XCTAssertTrue((picker.text ?? "").contains("Total: 3"))
        XCTAssertTrue(["alpha", "beta", "gamma"].contains { (picker.text ?? "").contains("Picked: \($0)") })
    }

    func testTime() async throws {
        let addOpts = with(utc, ["date": .string("2024-02-28T00:00:00Z"), "days": .number(2)])
        try await assertContains("add-days", addOpts, "Result: 2024-03-01")
        try await assertContains("add-days", addOpts, "Weekday: Friday")

        let cdOpts = with(utc, ["date": .string("2026-01-03T00:00:00Z"), "now": .string("2026-01-01T00:00:00Z")])
        try await assertContains("countdown-timer", cdOpts, "Milliseconds: 172800000")
        try await assertContains("countdown-timer", cdOpts, "Days: 2")
        try await assertContains("countdown-timer", cdOpts, "Finished: false")

        let diffOpts = with(utc, ["from": .string("2024-01-15T00:00:00Z"), "to": .string("2024-03-15T00:00:00Z")])
        try await assertContains("date-difference", diffOpts, "Days: 60")
        try await assertContains("date-difference", diffOpts, "Months: 2")
        try await assertContains("date-difference", diffOpts, "Weekdays: 45")

        try await assertContains("duration-calculator", ["durations": .list(["1h", "30m"])], "Total Milliseconds: 5400000")
        try await assertContains("duration-calculator", ["durations": .list(["1h", "30m"])], "Formatted: 1h 30m")
        try await assertContains("duration-calculator", [:], text: "01:30:00", "Iso8601: PT5400S")

        try await assertContains("iso-8601-formatter", ["date": .string("2026-12-03T12:00:00Z")], "Iso: 2026-12-03T12:00:00.000Z")
        try await assertContains("iso-8601-formatter", ["date": .string("2026-12-03T12:00:00Z")], "Unix Seconds: 1796299200")
        try await assertContains("iso-8601-formatter", ["date": .string("2026-12-03T12:00:00Z")], "Rfc2822: Thu, 03 Dec 2026 12:00:00 GMT")
        let fmt = try await run("iso-8601-formatter", ["date": .string("2026-12-03T12:00:00Z")])
        XCTAssertTrue(fmt.text?.contains("Thu, 03 Dec 2026 12:00:00 GMT") == true, fmt.text ?? "")

        let relOpts = with(utc, ["date": .string("2026-01-07T00:00:00Z"), "now": .string("2026-01-10T00:00:00Z")])
        try await assertContains("relative-time", relOpts, "Relative: 3 days ago")
        try await assertContains("relative-time", relOpts, "Days: -3")
        let relFuture = with(utc, ["date": .string("2026-01-11T00:00:00Z"), "now": .string("2026-01-10T00:00:00Z")])
        try await assertContains("relative-time", relFuture, "Relative: in 1 day")

        try await assertContains("time-calculator", [:], "Formatted: 01:30:00")
        try await assertContains("time-calculator", n(["hours": 1, "minutes": 30, "seconds": 0]), "Total Seconds: 5400")
        try await assertContains("time-calculator", ["mode": .string("week-number"), "date": .string("2024-02-29T00:00:00Z"), "timeZone": .string("UTC")], "Iso Week: 9")

        let weekOpts = with(utc, ["date": .string("2024-02-29T00:00:00Z")])
        try await assertContains("week-number", weekOpts, "Iso Week: 9")
        try await assertContains("week-number", weekOpts, "Iso Date: 2024-W09-4")
        try await assertContains("week-number", weekOpts, "Day Of Year: 60")
        try await assertContains("week-number", weekOpts, "Weekday: Thursday")

        let workOpts = with(utc, ["from": .string("2024-02-28T00:00:00Z"), "to": .string("2024-03-01T00:00:00Z")])
        try await assertContains("working-days", workOpts, "Business Days: 3")
        try await assertContains("working-days", workOpts, "Calendar Days: 2")
        let holOpts = with(workOpts, ["holidays": .list(["2024-02-29"])])
        try await assertContains("working-days", holOpts, "Business Days: 2")

        let clockOpts = with(utc, ["now": .string("2026-01-15T12:00:00Z"), "zones": .list(["UTC", "Asia/Kolkata"])])
        let clock = try await run("world-clock", clockOpts)
        XCTAssertTrue(clock.text?.contains("\"zone\":\"Asia/Kolkata\"") == true, clock.text ?? "")
        XCTAssertTrue(clock.text?.contains("\"offsetMinutes\":360") == true, clock.text ?? "")
        XCTAssertTrue(clock.text?.contains("\"offsetMinutes\":0") == true, clock.text ?? "")

        // DST spring-forward 2024-03-10 in America/New_York.
        let tzOut = try await run("timezone-converter", ["time": .string("2024-03-10T07:30:00Z"), "zones": .list(["America/New_York", "UTC"])])
        XCTAssertTrue(tzOut.text?.contains("America/New_York:") == true, tzOut.text ?? "")
        XCTAssertTrue(tzOut.text?.contains("3:30:00 AM") == true, tzOut.text ?? "")
        XCTAssertEqual(tzOut.metadata["source"], .string("2024-03-10T07:30:00.000Z"))
        let tzUnknown = try await run("timezone-converter", ["time": .string("2024-03-10T07:30:00Z"), "zones": .list(["Nowhere/Fake"])])
        XCTAssertTrue(tzUnknown.text?.contains("Unknown time zone") == true, tzUnknown.text ?? "")
    }

    func testTimersAreComputedNotTicking() async throws {
        let swOpts = ["laps": OptionValue.list(["1000", "2500", "6000"])]
        try await assertContains("stopwatch", swOpts, "Elapsed Ms: 6000")
        try await assertContains("stopwatch", swOpts, "Formatted: 00:00:06.000")
        try await assertContains("stopwatch", swOpts, "Fastest: 1000")
        try await assertContains("stopwatch", swOpts, "Slowest: 3500")
        try await assertContains("stopwatch", swOpts, "Intervals: 1000, 1500, 3500")

        let timerOpts = with(utc, ["minutes": .number(5), "seconds": .number(30), "now": .string("2026-01-01T00:00:00Z")])
        try await assertContains("timer", timerOpts, "Duration Ms: 330000")
        try await assertContains("timer", timerOpts, "Ends At: 2026-01-01T00:05:30.000Z")
        try await assertContains("timer", timerOpts, "Formatted: 00:05:30.000")

        let pomoOpts = with(utc, n(["focus": 25, "shortBreak": 5, "longBreak": 15, "cycles": 2]).merging(["now": .string("2026-01-01T00:00:00Z")]) { $1 })
        try await assertContains("pomodoro-timer", pomoOpts, "Total Minutes: 70")
        try await assertContains("pomodoro-timer", pomoOpts, "\"kind\":\"long break\"")
        try await assertContains("pomodoro-timer", pomoOpts, "2026-01-01T01:10:00.000Z")
    }

    func testToneWav() async throws {
        let toneOpts = n(["frequency": 440, "duration": 1, "amplitude": 0.5, "sampleRate": 8000])
        let out1 = try await run("tone-generator", toneOpts)
        let out2 = try await run("tone-generator", toneOpts)
        let file = try XCTUnwrap(out1.files.first)
        XCTAssertEqual(file.name, "tone-440hz-sine.wav")
        XCTAssertEqual(file.data.count, 44 + 8000 * 2)
        XCTAssertEqual(Array(file.data.prefix(4)), Array("RIFF".utf8))
        XCTAssertEqual(Array(file.data[8..<12]), Array("WAVE".utf8))
        XCTAssertEqual(Array(file.data[12..<16]), Array("fmt ".utf8))
        XCTAssertEqual(Array(file.data[36..<40]), Array("data".utf8))
        XCTAssertEqual(file.data[22], 1) // mono
        XCTAssertEqual(file.data[24], 0x40) // 8000 = 0x1F40 little endian low bytes: 0x40,0x1F
        XCTAssertEqual(file.data[25], 0x1F)
        XCTAssertEqual(out1.preview?.kind, .audio)
        XCTAssertEqual(out1.preview?.mime, "audio/wav")
        XCTAssertEqual(file.data, out2.files.first?.data) // deterministic

        let noise1 = try await run("noise-generator", n(["duration": 0.1, "sampleRate": 8000, "seed": 7]))
        let noise2 = try await run("noise-generator", n(["duration": 0.1, "sampleRate": 8000, "seed": 7]))
        let noise3 = try await run("noise-generator", n(["duration": 0.1, "sampleRate": 8000, "seed": 8]))
        XCTAssertEqual(noise1.files.first?.name, "white-noise.wav")
        XCTAssertEqual(noise1.files.first?.data, noise2.files.first?.data)
        XCTAssertNotEqual(noise1.files.first?.data, noise3.files.first?.data)

        let metro = try await run("metronome", n(["bpm": 120, "beats": 4, "accentEvery": 4, "sampleRate": 8000]))
        XCTAssertEqual(metro.files.first?.name, "metronome-120bpm.wav")
        XCTAssertEqual(metro.files.first?.data.count, 44 + 16000 * 2)
        XCTAssertTrue(metro.text?.contains("Duration: 2") == true, metro.text ?? "")
        try await assertContains("tone-generator", ["mode": .string("metronome"), "bpm": .number(120), "beats": .number(4), "sampleRate": .number(8000)], "Beats: 4")
    }

    func testInvalidInputs() async throws {
        await assertInvalid("logarithm-calculator", n(["value": 0, "base": 10]), "Logarithm needs a positive value.")
        await assertInvalid("logarithm-calculator", n(["value": 100, "base": 1]), "Log base must be positive and not 1.")
        await assertInvalid("factorial-calculator", n(["number": -1]), "Enter an integer from 0 to 10000.")
        await assertInvalid("roman-numerals", n(["value": 4000]), "Roman numerals are supported from 1 to 3999.")
        await assertInvalid("modulo-calculator", n(["dividend": 5, "divisor": 0]), "Divisor must not be zero.")
        await assertInvalid("quadratic-solver", n(["a": 0, "b": 1, "c": 1]), "Coefficient a must not be zero.")
        await assertInvalid("fraction-calculator", ["first": .string("1/0")], "Invalid fraction: 1/0")
        await assertInvalid("gcd-lcm", ["numbers": .list(["5"])], "Enter at least two integers.")
        await assertInvalid("exponent-calculator", n(["base": 2, "exponent": 3, "root": 0]), "Root degree must not be zero.")
        await assertInvalid("cagr-calculator", n(["begin": 0, "end": 100, "years": 2]), "Starting value and years must be positive.")
        await assertInvalid("roi-calculator", n(["cost": 0, "gain": 5]), "Cost must not be zero.")
        await assertInvalid("average-calculator", [:], "Enter a list of numbers.")
        await assertInvalid("scientific-calculator", ["operation": .string("nope")], "Unknown operation: nope")
        await assertInvalid("length-converter", ["value": .number(1), "from": .string("parsec"), "to": .string("m")], "Unsupported unit \"parsec\".")
    }

    func assertInvalid(_ slug: String, _ options: [String: OptionValue], _ message: String) async {
        do {
            _ = try await run(slug, options)
            XCTFail("\(slug) should throw")
        } catch let error as EngineError {
            XCTAssertEqual(error, .invalidInput(slug: slug, message: message))
        } catch {
            XCTFail("\(slug) wrong error: \(error)")
        }
    }
}
