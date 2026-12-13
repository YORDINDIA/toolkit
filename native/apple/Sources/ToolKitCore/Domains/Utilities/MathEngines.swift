import Foundation

func mathEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func add(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) {
        engines[slug] = slugEngine(slug, body)
    }

    add("amount-in-words") { input in
        let amount = uNum(input, "amount", 1250.5)
        let currency = uStr(input, "currency", "USD")
        return computedOutput([("amount", .n(amount)), ("currency", .s(currency)),
            ("words", .s(try uAmountInWords(amount, currency: currency, slug: "amount-in-words")))])
    }

    add("exponent-calculator") { input in
        let base = uNum(input, "base", 2); let exponent = uNum(input, "exponent", 8); let root = uNum(input, "root", 2)
        if root == 0 { throw invalid("exponent-calculator", "Root degree must not be zero.") }
        let nthRoot: Double = (base < 0 && jsRoundHalfUp(root).truncatingRemainder(dividingBy: 2) == 0) ? .nan : pow(abs(base), 1 / root) * (base.sign == .minus ? -1 : 1)
        return computedOutput([("base", .n(base)), ("exponent", .n(exponent)),
            ("power", .n(uRound(pow(base, exponent), 12))), ("rootDegree", .n(root)),
            ("nthRoot", .n(uRound(nthRoot, 12))), ("reciprocal", .n(uRound(1 / max(1e-12, pow(base, exponent)), 12)))])
    }

    add("factorial-calculator") { input in
        let n = Int(floor(uNum(input, "number", 20)))
        if n < 0 || n > 10000 { throw invalid("factorial-calculator", "Enter an integer from 0 to 10000.") }
        // Big-integer in base 1e9 little-endian; Decimal caps at 38 digits.
        var limbs: [UInt64] = [1]
        if n >= 2 {
            for i in 2...n {
                var carry: UInt64 = 0
                for j in limbs.indices {
                    let v = limbs[j] * UInt64(i) + carry
                    limbs[j] = v % 1_000_000_000
                    carry = v / 1_000_000_000
                }
                while carry > 0 { limbs.append(carry % 1_000_000_000); carry /= 1_000_000_000 }
            }
        }
        let exact = String(limbs.last!) + limbs.dropLast().reversed().map { String(format: "%09d", $0) }.joined()
        let digits = exact.count
        let truncated = String(exact.prefix(80))
        return computedOutput([("number", .n(Double(n))), ("digits", .n(Double(digits))),
            ("factorial", .s(digits <= 80 ? truncated : "\(truncated)… (\(digits) digits)")), ("exact", .s(exact))])
    }

    add("fraction-calculator") { input in
        func gcd(_ a: Double, _ b: Double) -> Double {
            var x = abs(a); var y = abs(b)
            while y != 0 { let t = y; y = x.truncatingRemainder(dividingBy: y); x = t }
            return x == 0 ? 1 : x
        }
        func parse(_ value: String) throws -> (Double, Double) {
            let parts = value.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            let numerator = parts.first.flatMap { Double($0) } ?? .nan
            let denominator = parts.count > 1 ? (Double(parts[1]) ?? .nan) : 1
            guard numerator.isFinite, denominator.isFinite, denominator != 0 else { throw invalid("fraction-calculator", "Invalid fraction: \(value)") }
            return (numerator, denominator)
        }
        let (aNum, aDen) = try parse(uStr(input, "first", "1/2"))
        let (bNum, bDen) = try parse(uStr(input, "second", "1/3"))
        let operation = uStr(input, "operation", "add")
        var numerator = 0.0; var denominator = 1.0
        switch operation {
        case "add": numerator = aNum * bDen + bNum * aDen; denominator = aDen * bDen
        case "subtract": numerator = aNum * bDen - bNum * aDen; denominator = aDen * bDen
        case "multiply": numerator = aNum * bNum; denominator = aDen * bDen
        case "divide": numerator = aNum * bDen; denominator = aDen * bNum
        default: throw invalid("fraction-calculator", "Use add, subtract, multiply or divide.")
        }
        if denominator == 0 { throw invalid("fraction-calculator", "Division by zero.") }
        let divisor = gcd(numerator, denominator)
        let whole = floor(numerator / denominator)
        let mixed = whole != 0 ? "\(jsDisplayNumber(whole)) \(jsDisplayNumber(abs(numerator.truncatingRemainder(dividingBy: divisor)) / divisor))/\(jsDisplayNumber(abs(denominator / divisor)))" : ""
        return computedOutput([("first", .s("\(jsDisplayNumber(aNum))/\(jsDisplayNumber(aDen))")),
            ("second", .s("\(jsDisplayNumber(bNum))/\(jsDisplayNumber(bDen))")), ("operation", .s(operation)),
            ("result", .s("\(jsDisplayNumber(numerator / divisor))/\(jsDisplayNumber(denominator / divisor))")),
            ("decimal", .n(uRound(numerator / denominator, 10))), ("mixed", .s(mixed))])
    }

    add("gcd-lcm") { input in
        func gcd(_ a: Double, _ b: Double) -> Double {
            var x = abs(a.rounded(.down)); var y = abs(b.rounded(.down))
            while y != 0 { let t = y; y = x.truncatingRemainder(dividingBy: y); x = t }
            return x
        }
        var values = uList(input, "numbers").compactMap { Double($0) }.filter { $0.isFinite }
        if values.count < 2 { values = uNumbersFromText(input.text ?? "") }
        if values.count < 2 { throw invalid("gcd-lcm", "Enter at least two integers.") }
        let g = values.reduce(values[0]) { gcd($0, $1) }
        let l = values.reduce(1.0) { abs($0 * $1) / gcd($0, $1) }
        return computedOutput([("numbers", .arr(values.map(UVal.n))), ("gcd", .n(g)), ("lcm", .n(abs(l))), ("coprime", .b(g == 1))])
    }

    add("logarithm-calculator") { input in
        let value = uNum(input, "value", 100); let base = uNum(input, "base", 10)
        if value <= 0 { throw invalid("logarithm-calculator", "Logarithm needs a positive value.") }
        if base <= 0 || base == 1 { throw invalid("logarithm-calculator", "Log base must be positive and not 1.") }
        return computedOutput([("value", .n(value)), ("base", .n(base)),
            ("log", .n(uRound(log(value) / log(base), 10))), ("ln", .n(uRound(log(value), 10))),
            ("log2", .n(uRound(log2(value), 10))), ("log10", .n(uRound(log10(value), 10)))])
    }

    add("modulo-calculator") { input in
        let dividend = uNum(input, "dividend", 17); let divisor = uNum(input, "divisor", 5)
        if divisor == 0 { throw invalid("modulo-calculator", "Divisor must not be zero.") }
        let remainder = dividend.truncatingRemainder(dividingBy: divisor)
        let euclidean = uRound(remainder.truncatingRemainder(dividingBy: divisor) + divisor, 10)
        // Web: ((remainder % divisor) + divisor) % divisor, then rounds for display via round(.,10) on euclideanModulo field itself.
        let eucl = uRound((remainder.truncatingRemainder(dividingBy: divisor) + divisor).truncatingRemainder(dividingBy: divisor), 10)
        _ = euclidean
        return computedOutput([("dividend", .n(dividend)), ("divisor", .n(divisor)),
            ("quotient", .n((dividend / divisor).rounded(.towardZero))),
            ("remainder", .n(uRound(remainder, 10))), ("euclideanModulo", .n(eucl)),
            ("note", .s("JS remainder keeps the dividend sign; Euclidean modulo is always non-negative."))])
    }

    add("number-to-words") { input in
        let raw = (uHas(input, "value") ? uStr(input, "value", "") : (input.text ?? "1234")).replacingOccurrences(of: ",", with: "")
        guard let value = Double(raw.trimmingCharacters(in: .whitespaces)), value.isFinite else { throw invalid("number-to-words", "Enter a valid number.") }
        return computedOutput([("value", .n(value)), ("words", .s(try uNumberToWords(value, slug: "number-to-words")))])
    }

    add("prime-checker") { input in
        let n = Int(floor(uNum(input, "number", 97)))
        if n < 0 { throw invalid("prime-checker", "Enter a non-negative integer.") }
        func isPrime(_ m: Int) -> Bool {
            if m < 2 { return false }
            if m % 2 == 0 { return m == 2 }
            var i = 3
            while i * i <= m { if m % i == 0 { return false }; i += 2 }
            return true
        }
        var remainder = n; var factors: [Int] = []
        var p = 2
        while p <= remainder {
            while remainder % p == 0 { factors.append(p); remainder /= p }
            p += 1
        }
        var next = n + 1
        while !isPrime(next) { next += 1 }
        var previous = n - 1
        while previous > 1 && !isPrime(previous) { previous -= 1 }
        let distinct = Array(Set(factors)).sorted()
        return computedOutput([("number", .n(Double(n))), ("isPrime", .b(isPrime(n))),
            ("factorization", .s(factors.isEmpty ? "—" : factors.map(String.init).joined(separator: " × "))),
            ("distinctFactors", .arr(distinct.map { UVal.n(Double($0)) })), ("nextPrime", .n(Double(next))),
            ("previousPrime", .n(Double(max(2, previous))))])
    }

    add("quadratic-solver") { input in
        let a = uNum(input, "a", 1); let b = uNum(input, "b", -3); let c = uNum(input, "c", 2)
        if a == 0 { throw invalid("quadratic-solver", "Coefficient a must not be zero.") }
        let discriminant = b * b - 4 * a * c
        if discriminant >= 0 {
            let root1 = (-b + sqrt(discriminant)) / (2 * a)
            let root2 = (-b - sqrt(discriminant)) / (2 * a)
            return computedOutput([("a", .n(a)), ("b", .n(b)), ("c", .n(c)),
                ("discriminant", .n(uRound(discriminant, 8))),
                ("type", .s(discriminant == 0 ? "repeated real root" : "two real roots")),
                ("roots", .arr([.n(uRound(root1, 8)), .n(uRound(root2, 8))])),
                ("vertex", .json("{\"x\":\(jsonNum(uRound(-b / (2 * a), 8))),\"y\":\(jsonNum(uRound(c - b * b / (4 * a), 8)))}"))])
        }
        let real = -b / (2 * a)
        let imaginary = sqrt(-discriminant) / (2 * a)
        return computedOutput([("a", .n(a)), ("b", .n(b)), ("c", .n(c)),
            ("discriminant", .n(uRound(discriminant, 8))), ("type", .s("complex conjugates")),
            ("roots", .arr([.s("\(jsDisplayNumber(uRound(real, 8))) + \(jsDisplayNumber(uRound(imaginary, 8)))i"),
                            .s("\(jsDisplayNumber(uRound(real, 8))) - \(jsDisplayNumber(uRound(imaginary, 8)))i")])),
            ("vertex", .json("{\"x\":\(jsonNum(uRound(real, 8))),\"y\":\(jsonNum(uRound(c - b * b / (4 * a), 8)))}"))])
    }

    add("roman-numerals") { input in
        let direction = uStr(input, "direction", uStr(input, "romanDirection", "to"))
        if direction == "from" {
            let roman = uHas(input, "value") ? uStr(input, "value", "XIV") : uStr(input, "roman", "XIV")
            return computedOutput([("direction", .s(direction)), ("roman", .s(roman)), ("decimal", .n(Double(try uFromRoman(roman, slug: "roman-numerals"))))])
        }
        let value = Int(jsRoundHalfUp(uNum(input, "value", 2026)))
        return computedOutput([("direction", .s(direction)), ("value", .n(Double(value))), ("roman", .s(try uToRoman(value, slug: "roman-numerals")))])
    }

    let sciSelf: @Sendable (ToolInput) throws -> ToolOutput = { input in
        let operation = uStr(input, "operation", "sin")
        let x = uNum(input, "x", 45); let y = uNum(input, "y", 2)
        let degrees = uHas(input, "degrees") ? uBool(input, "degrees", true) : true
        let radians = degrees ? x * Double.pi / 180 : x
        func asinDeg(_ v: Double) -> Double { degrees ? asin(max(-1, min(1, v))) * 180 / Double.pi : asin(max(-1, min(1, v))) }
        func acosDeg(_ v: Double) -> Double { degrees ? acos(max(-1, min(1, v))) * 180 / Double.pi : acos(max(-1, min(1, v))) }
        func atanDeg(_ v: Double) -> Double { degrees ? atan(v) * 180 / Double.pi : atan(v) }
        let table: [String: Double] = [
            "sin": sin(radians), "cos": cos(radians), "tan": tan(radians),
            "asin": asinDeg(x), "acos": acosDeg(x), "atan": atanDeg(x),
            "sqrt": sqrt(max(0, x)), "cbrt": cbrt(x), "ln": log(x), "log10": log10(x), "log2": log2(x),
            "exp": exp(x), "abs": abs(x), "floor": floor(x), "ceil": ceil(x), "round": jsRoundHalfUp(x),
            "power": pow(x, y), "reciprocal": 1 / x, "sinh": sinh(radians), "cosh": cosh(radians), "tanh": tanh(radians),
        ]
        // Web checks membership before its factorial branch, so "factorial" throws like any unknown operation.
        guard let result = table[operation] else { throw invalid("scientific-calculator", "Unknown operation: \(operation)") }
        return computedOutput([("operation", .s(operation)), ("x", .n(x)), ("y", .n(y)), ("degrees", .b(degrees)),
            ("result", .n(uRound(result, 12))), ("factorial", .s(""))])
    }

    engines["scientific-calculator"] = USlugEngine(slug: "scientific-calculator") { input, _ in
        let mode = uStr(input, "mode", "")
        if mode != "scientific-calculator" && !mode.isEmpty, let target = engines[mode] {
            return try await target.run(input)
        }
        return try sciSelf(input)
    }
    return engines
}
