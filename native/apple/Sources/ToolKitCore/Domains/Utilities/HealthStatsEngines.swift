import Foundation

func healthStatsEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func add(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) {
        engines[slug] = slugEngine(slug, body)
    }

    add("age-calculator") { input in
        let tz = uTimeZone(input)
        let now = try uNow(input, tz: tz, slug: "age-calculator")
        var birthText = uStr(input, "birthDate", "")
        if birthText.isEmpty, let text = input.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { birthText = text }
        let birth = try uParseDate(birthText, tz: tz, now: now, slug: "age-calculator")
        if birth > now { throw invalid("age-calculator", "Birth date must be in the past.") }
        let d = uDiffCalendar(birth, now, tz: tz)
        let cal = uCalendar(tz)
        let bc = cal.dateComponents([.month, .day, .hour, .minute, .second], from: birth)
        let nowYear = cal.component(.year, from: now)
        var nextComps = DateComponents()
        nextComps.year = nowYear; nextComps.month = bc.month; nextComps.day = bc.day
        nextComps.hour = bc.hour; nextComps.minute = bc.minute; nextComps.second = bc.second
        var next = cal.date(from: nextComps) ?? now
        if next < now {
            nextComps.year = nowYear + 1
            next = cal.date(from: nextComps) ?? next
        }
        return computedOutput([
            ("birthDate", .s(uISODate(birth))), ("years", .n(Double(d.years))),
            ("months", .n(Double(d.months))), ("days", .n(Double(d.days))), ("totalDays", .n(Double(d.days))),
            ("nextBirthday", .s(uISODate(next))),
            ("daysToBirthday", .n(ceil(next.timeIntervalSince(now) / 86400))),
        ])
    }

    add("calorie-calculator") { input in
        let weight = uNum(input, "weightKg", 70); let height = uNum(input, "heightCm", 175)
        let age = uNum(input, "age", 30); let sex = uStr(input, "sex", "male"); let activity = uNum(input, "activity", 1.55)
        let bmr = 10 * weight + 6.25 * height - 5 * age + (sex == "female" ? -161 : 5)
        let tdee = bmr * activity
        let goal = uStr(input, "goal", "maintain")
        let adjustment = goal == "lose" ? -500.0 : goal == "gain" ? 500.0 : 0.0
        return computedOutput([("weightKg", .n(weight)), ("heightCm", .n(height)), ("age", .n(age)),
            ("sex", .s(sex)), ("activity", .n(activity)), ("bmr", .n(uRound(bmr, 1))),
            ("tdee", .n(uRound(tdee, 1))), ("goal", .s(goal)), ("targetCalories", .n(uRound(tdee + adjustment, 1)))])
    }

    add("bmi-calculator") { input in
        let heightCm = uNum(input, "heightCm", 175); let weightKg = uNum(input, "weightKg", 70)
        let bmi = weightKg / pow(heightCm / 100, 2)
        let category = bmi < 18.5 ? "Underweight" : bmi < 25 ? "Healthy" : bmi < 30 ? "Overweight" : "Obese"
        return computedOutput([("heightCm", .n(heightCm)), ("weightKg", .n(weightKg)), ("bmi", .n(uRound(bmi, 2))),
            ("category", .s(category)), ("healthyWeightMin", .n(uRound(18.5 * pow(heightCm / 100, 2), 2))),
            ("healthyWeightMax", .n(uRound(24.9 * pow(heightCm / 100, 2), 2)))])
    }

    add("pace-calculator") { input in
        let distanceKm = uNum(input, "distanceKm", 42.195)
        let hours = uNum(input, "hours", 3); let minutes = uNum(input, "minutes", 30); let seconds = uNum(input, "seconds", 0)
        let totalSeconds = hours * 3600 + minutes * 60 + seconds
        let pace = totalSeconds / max(1e-9, distanceKm)
        let speedKmh = distanceKm / (totalSeconds / 3600)
        func fmt(_ s: Double) -> String {
            // Web: floor minutes, round seconds (may print :60 for 59.6+).
            "\(Int(floor(s / 60))):\(String(format: "%02d", Int(jsRoundHalfUp(s.truncatingRemainder(dividingBy: 60)))) )"
        }
        func pred(_ d: Double) -> String { fmt(uRound(pace * d, 0)) }
        return computedOutput([("distanceKm", .n(distanceKm)), ("totalSeconds", .n(totalSeconds)),
            ("pacePerKm", .s(fmt(pace))), ("pacePerMile", .s(fmt(pace * 1.609344))),
            ("speedKmh", .n(uRound(speedKmh, 3))), ("predict5k", .s(pred(5))), ("predict10k", .s(pred(10))),
            ("predictHalf", .s(pred(21.0975))), ("predictFull", .s(pred(42.195)))])
    }

    add("average-calculator") { input in
        var values = uNumbersFromText(input.text ?? "")
        if values.isEmpty { values = uList(input, "values").compactMap { Double($0) }.filter { $0.isFinite } }
        if values.isEmpty { throw invalid("average-calculator", "Enter a list of numbers.") }
        let sum = values.reduce(0, +)
        return computedOutput([("count", .n(Double(values.count))), ("sum", .n(uRound(sum, 8))),
            ("mean", .n(uRound(sum / Double(values.count), 8))), ("min", .n(values.min() ?? 0)), ("max", .n(values.max() ?? 0))])
    }

    add("weighted-average") { input in
        var pairs: [[Double]] = uList(input, "items").compactMap { row in
            let parts = row.components(separatedBy: CharacterSet(charactersIn: "|,:;")).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 2, let a = Double(parts[0]), let b = Double(parts[1]), a.isFinite, b.isFinite else { return nil }
            return [a, b]
        }
        if pairs.isEmpty {
            let nums = uNumbersFromText(input.text ?? "")
            nums.enumerated().forEach { index, value in
                if index % 2 == 0 { pairs.append([value, 1]) } else { pairs[pairs.count - 1][1] = value }
            }
        }
        if pairs.isEmpty { throw invalid("weighted-average", "Enter value and weight pairs, one per line.") }
        let totalWeight = pairs.reduce(0) { $0 + $1[1] }
        if totalWeight == 0 { throw invalid("weighted-average", "Total weight must not be zero.") }
        let weightedSum = pairs.reduce(0) { $0 + $1[0] * $1[1] }
        return computedOutput([("pairs", .n(Double(pairs.count))), ("totalWeight", .n(uRound(totalWeight, 8))),
            ("weightedSum", .n(uRound(weightedSum, 8))), ("weightedAverage", .n(uRound(weightedSum / totalWeight, 8)))])
    }

    add("resolution-calculator") { input in
        let width = uNum(input, "width", 1920); let height = uNum(input, "height", 1080)
        // Web uses ppi (default 96); catalog exposes diagonal instead. Support both.
        let ppi: Double
        if uHas(input, "ppi") {
            ppi = uNum(input, "ppi", 96)
        } else if uHas(input, "diagonal") {
            let diag = uNum(input, "diagonal", 27)
            ppi = hypot(width, height) / diag
        } else {
            ppi = 96
        }
        func gcd(_ a: Double, _ b: Double) -> Double {
            var x = a; var y = b
            while y != 0 { let t = y; y = x.truncatingRemainder(dividingBy: y); x = t }
            return x == 0 ? 1 : x
        }
        let divisor = gcd(width, height)
        let diagonalInches = sqrt(width * width + height * height) / ppi
        // Web pixelsPerMegapixel field actually repeats megapixels with 4 digits.
        return computedOutput([("width", .n(width)), ("height", .n(height)),
            ("megapixels", .n(uRound(width * height / 1e6, 3))),
            ("aspectRatio", .s("\(jsDisplayNumber(width / divisor)):\(jsDisplayNumber(height / divisor))")),
            ("diagonalInches", .n(uRound(diagonalInches, 2))),
            ("pixelsPerMegapixel", .n(uRound(width * height / 1e6, 4))),
            ("fourK", .b(width >= 3840 && height >= 2160)), ("hd", .b(width >= 1280 && height >= 720))])
    }

    engines["bmi-calculator"] = engines["bmi-calculator"] // placeholder replaced below
    // Umbrella slug is bmi-calculator itself; mode dispatch mirrors web bmi-calculator.ts.
    let selfEngine = engines["bmi-calculator"]!
    engines["bmi-calculator"] = USlugEngine(slug: "bmi-calculator") { input, _ in
        let mode = uStr(input, "mode", "")
        if ["calorie-calculator", "age-calculator", "pace-calculator"].contains(mode), let target = engines[mode] {
            return try await target.run(input)
        }
        return try await selfEngine.run(input)
    }
    return engines
}
