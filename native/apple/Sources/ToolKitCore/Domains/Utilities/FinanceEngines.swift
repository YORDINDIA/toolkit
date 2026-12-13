import Foundation

func financeEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func add(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) {
        engines[slug] = slugEngine(slug, body)
    }
    let slug = "compound-interest"

    let compoundSelf: @Sendable (ToolInput) throws -> ToolOutput = { input in
        let principal = uNum(input, "principal", 1000)
        let rate = uNum(input, "rate", 5)
        let years = uNum(input, "years", 10)
        let compounds = uNum(input, "compounds", 12)
        let contribution = uNum(input, "contribution", 0)
        let futureValue = uCompound(principal: principal, rate: rate, years: years, compoundsPerYear: compounds, contribution: contribution)
        let invested = principal + contribution * years * compounds
        return computedOutput([
            ("principal", .n(principal)), ("rate", .n(rate)), ("years", .n(years)),
            ("compounds", .n(compounds)), ("contribution", .n(contribution)),
            ("futureValue", .n(uRound(futureValue, 2))), ("totalContributions", .n(uRound(invested, 2))),
            ("interest", .n(uRound(futureValue - invested, 2))),
        ])
    }

    add("cagr-calculator") { input in
        let begin = uNum(input, "begin", 1000); let end = uNum(input, "end", 2000); let years = uNum(input, "years", 10)
        return computedOutput([("begin", .n(begin)), ("end", .n(end)), ("years", .n(years)),
                               ("cagrPercent", .n(uRound(try uCagr(begin: begin, end: end, years: years, slug: "cagr-calculator"), 6))),
                               ("multiple", .n(uRound(end / max(1e-9, begin), 6)))])
    }
    add("discount-calculator") { input in
        let price = uNum(input, "price", 100); let percent = uNum(input, "percent", 20)
        func disc(_ p: Double, _ pc: Double) -> (sale: Double, save: Double) { let s = p * pc / 100; return (p - s, s) }
        let first = disc(price, percent); let second = disc(first.sale, uNum(input, "second", 0))
        return computedOutput([("price", .n(price)), ("percent", .n(percent)),
            ("savings", .n(uRound(first.save, 2))), ("salePrice", .n(uRound(first.sale, 2))),
            ("stackedSalePrice", .n(uRound(second.sale, 2))),
            ("effectiveDiscountPercent", .n(uRound(((price - second.sale) / max(1e-9, price)) * 100, 4)))])
    }
    add("electricity-cost-calculator") { input in
        let watts = uNum(input, "watts", 1000); let hours = uNum(input, "hours", 8); let rate = uNum(input, "ratePerKwh", 0.25)
        let kwh = watts * hours / 1000
        return computedOutput([("watts", .n(watts)), ("hours", .n(hours)), ("ratePerKwh", .n(rate)),
            ("kwhPerDay", .n(uRound(kwh, 4))), ("costPerDay", .n(uRound(kwh * rate, 2))),
            ("costPerMonth", .n(uRound(kwh * rate * 30, 2))), ("costPerYear", .n(uRound(kwh * rate * 365, 2)))])
    }
    add("emi-calculator") { input in
        let principal = uNum(input, "principal", 100000); let rate = uNum(input, "rate", 8); let years = uNum(input, "years", 5)
        let months = Double(max(1, Int(jsRoundHalfUp(years * 12))))
        let emi = try uPmt(principal: principal, annualRate: rate, periods: months, slug: "emi-calculator")
        return computedOutput([("principal", .n(principal)), ("rate", .n(rate)), ("years", .n(years)),
            ("emi", .n(uRound(emi, 2))), ("totalPaid", .n(uRound(emi * months, 2))),
            ("totalInterest", .n(uRound(emi * months - principal, 2)))])
    }
    add("freelance-rate-calculator") { input in
        let incomeGoal = uNum(input, "incomeGoal", 80000); let costs = uNum(input, "costs", 6000); let taxPercent = uNum(input, "taxPercent", 25)
        let billableHours = max(1, uNum(input, "billableHours", 1000)); let billableDays = max(1, uNum(input, "billableDays", 125))
        let required = (incomeGoal + costs) / (1 - min(95, taxPercent) / 100)
        return computedOutput([("incomeGoal", .n(incomeGoal)), ("costs", .n(costs)), ("taxPercent", .n(taxPercent)),
            ("billableHours", .n(billableHours)), ("billableDays", .n(billableDays)),
            ("requiredRevenue", .n(uRound(required, 2))), ("hourlyRate", .n(uRound(required / billableHours, 2))),
            ("dayRate", .n(uRound(required / billableDays, 2)))])
    }
    add("fuel-cost-calculator") { input in
        let distance = uNum(input, "distanceKm", 300); let economy = uNum(input, "economy", 7); let price = uNum(input, "pricePerLitre", 1.8)
        let litres = distance / 100 * economy
        return computedOutput([("distanceKm", .n(distance)), ("economyLPer100Km", .n(economy)), ("pricePerLitre", .n(price)),
            ("litres", .n(uRound(litres, 3))), ("cost", .n(uRound(litres * price, 2))),
            ("costPerKm", .n(uRound(litres * price / max(1e-9, distance), 4)))])
    }
    add("inflation-calculator") { input in
        let amount = uNum(input, "amount", 100); let rate = uNum(input, "rate", 3); let years = uNum(input, "years", 10)
        let mult = pow(1 + rate / 100, years)
        return computedOutput([("amount", .n(amount)), ("rate", .n(rate)), ("years", .n(years)),
            ("futureCost", .n(uRound(amount * mult, 2))), ("purchasingPower", .n(uRound(amount / mult, 2))),
            ("priceLevelMultiple", .n(uRound(mult, 6)))])
    }
    let loanBody: @Sendable (ToolInput, String, String) throws -> ToolOutput = { input, amountKey, s in
        let principal = uNum(input, "principal", 250000); let rate = uNum(input, "rate", 6.5); let years = uNum(input, "years", 30)
        let rows = try uAmortization(principal: principal, annualRate: rate, years: years, slug: s)
        let monthly = try uPmt(principal: principal, annualRate: rate, periods: jsRoundHalfUp(years * 12), slug: s)
        let totalInterest = rows.reduce(0) { $0 + $1.interest }
        return computedOutput([(amountKey, .n(principal)), ("rate", .n(rate)), ("years", .n(years)),
            ("monthlyPayment", .n(uRound(monthly, 2))), ("totalInterest", .n(uRound(totalInterest, 2))),
            ("totalPaid", .n(uRound(principal + totalInterest, 2))), ("payments", .n(Double(rows.count))),
            ("firstYear", firstYearJSON(rows))])
    }
    add("loan-calculator") { try loanBody($0, "loanAmount", "loan-calculator") }
    add("mortgage-calculator") { try loanBody($0, "mortgageAmount", "mortgage-calculator") }
    add("percentage-calculator") { input in
        // Web reads its sub-mode from `mode`; the catalog preset mode (the slug) falls through to percentOf.
        let rawMode = uHas(input, "percentMode") ? uStr(input, "percentMode", "percentOf") : uStr(input, "mode", "percentOf")
        let m = ["whatPercent", "change", "difference", "percentOfTotal"].contains(rawMode) ? rawMode : "percentOf"
        let a = uNum(input, "a", 0); let b = uNum(input, "b", 0)
        if m == "whatPercent" { return computedOutput([("mode", .s(m)), ("result", .n(b == 0 ? 0 : uRound(a / b * 100, 6))), ("unit", .s("%"))]) }
        if m == "change" { return computedOutput([("mode", .s(m)), ("result", .n(a == 0 ? 0 : uRound((b - a) / a * 100, 6))), ("unit", .s("%"))]) }
        if m == "difference" { return computedOutput([("mode", .s(m)), ("result", .n(uRound(b - a, 6)))]) }
        if m == "percentOfTotal" { return computedOutput([("mode", .s(m)), ("result", .n(b == 0 ? 0 : uRound(a / b * 100, 6))), ("unit", .s("%"))]) }
        return computedOutput([("mode", .s("percentOf")), ("result", .n(uRound(a * b / 100, 6))), ("of", .n(a)), ("percent", .n(b))])
    }
    add("percentage-change") { input in
        let before = uNum(input, "before", 0); let after = uNum(input, "after", 0)
        let change = after - before
        let percent = before == 0 ? 0 : change / abs(before) * 100
        return computedOutput([("before", .n(before)), ("after", .n(after)), ("change", .n(uRound(change, 6))),
            ("percentChange", .n(uRound(percent, 6))),
            ("direction", .s(change > 0 ? "increase" : change < 0 ? "decrease" : "unchanged"))])
    }
    add("proportion-calculator") { input in
        func gcd(_ a: Double, _ b: Double) -> Double {
            var x = abs(a.rounded(.down)); var y = abs(b.rounded(.down))
            while y != 0 { let t = y; y = x.truncatingRemainder(dividingBy: y); x = t }
            return x == 0 ? 1 : x
        }
        let a = uNum(input, "a", 2); let b = uNum(input, "b", 3); let c = uNum(input, "c", 10); let d = uNum(input, "d", 0)
        let divisor = gcd(a, b) == 0 ? 1 : gcd(a, b)
        let x = a == 0 ? 0 : c * b / a
        var rows: [(String, UVal)] = [("a", .n(a)), ("b", .n(b)), ("c", .n(c)), ("d", .n(d)),
            ("simplified", .s("\(jsDisplayNumber(a / divisor)):\(jsDisplayNumber(b / divisor))")),
            ("solveFor", .s(d == 0 ? "x" : "d")), ("x", .n(uRound(x, 8))),
            ("dValue", .n(c == 0 ? 0 : uRound(b * d / a, 8)))]
        if d != 0 { rows.append(("proportionHolds", .b(abs(a * d - b * c) < 1e-9))) }
        return computedOutput(rows)
    }
    add("ratio-calculator") { input in
        func gcd(_ a: Double, _ b: Double) -> Double {
            var x = abs(jsRoundHalfUp(a)); var y = abs(jsRoundHalfUp(b))
            while y != 0 { let t = y; y = x.truncatingRemainder(dividingBy: y); x = t }
            return x == 0 ? 1 : x
        }
        let a = uNum(input, "a", 4); let b = uNum(input, "b", 6)
        let divisor = gcd(a, b)
        let sa = a / divisor; let sb = b / divisor
        let solve = uStr(input, "solve", "x"); let c = uNum(input, "c", 0); let d = uNum(input, "d", 0)
        let x = sa == 0 ? 0 : c / sa * sb
        return computedOutput([("a", .n(a)), ("b", .n(b)),
            ("simplified", .s("\(jsDisplayNumber(sa)):\(jsDisplayNumber(sb))")), ("divisor", .n(divisor)),
            ("solve", .s(solve)), ("c", .n(c)), ("d", .n(d)), ("x", .n(uRound(x, 6))),
            ("note", .s(d != 0 ? "Check: \(jsDisplayNumber(c)):\(jsDisplayNumber(d)) = \(jsDisplayNumber(a)):\(jsDisplayNumber(b)) when x=\(jsDisplayNumber(uRound(x, 6)))" : ""))])
    }
    add("roi-calculator") { input in
        let cost = uNum(input, "cost", 1000); let gain = uNum(input, "gain", 1500); let years = uNum(input, "years", 1)
        if cost == 0 { throw invalid("roi-calculator", "Cost must not be zero.") }
        let r = (gain - cost) / cost * 100
        let annualized = years > 0 ? (pow(1 + r / 100, 1 / years) - 1) * 100 : r
        return computedOutput([("cost", .n(cost)), ("gain", .n(gain)), ("years", .n(years)),
            ("profit", .n(uRound(gain - cost, 2))), ("roiPercent", .n(uRound(r, 4))),
            ("annualizedPercent", .n(uRound(annualized, 4)))])
    }
    add("rule-of-72") { input in
        let rate = uNum(input, "rate", 8); let start = uNum(input, "start", 1000)
        return computedOutput([("rate", .n(rate)), ("years", .n(uRound(72 / max(0.0001, rate), 4))),
            ("doubled", .n(uRound(start * 2, 2))),
            ("exactYears", .n(uRound(log(2) / log(1 + rate / 100), 4)))])
    }
    add("salary-calculator") { input in
        let rate = uNum(input, "rate", 30); let period = uStr(input, "period", "hourly")
        let hours = uNum(input, "hours", 40); let weeks = uNum(input, "weeks", 52)
        let annual = period == "hourly" ? rate * hours * weeks : period == "daily" ? rate * 260 : period == "monthly" ? rate * 12 : rate
        return computedOutput([("rate", .n(rate)), ("period", .s(period)), ("hoursPerWeek", .n(hours)),
            ("weeksPerYear", .n(weeks)), ("hourly", .n(uRound(annual / (hours * weeks), 2))),
            ("daily", .n(uRound(annual / 260, 2))), ("weekly", .n(uRound(annual / 52, 2))),
            ("monthly", .n(uRound(annual / 12, 2))), ("annual", .n(uRound(annual, 2)))])
    }
    add("savings-goal") { input in
        let goal = uNum(input, "goal", 10000); let current = uNum(input, "current", 1000)
        let monthly = uNum(input, "monthly", 500); let rate = uNum(input, "rate", 5)
        let r = rate / 100 / 12
        var value = current; var months = 0
        while value < goal && months < 1200 { value = value * (1 + r) + monthly; months += 1 }
        return computedOutput([("goal", .n(goal)), ("current", .n(current)), ("monthly", .n(monthly)), ("rate", .n(rate)),
            ("months", .n(Double(months))), ("years", .n(uRound(Double(months) / 12, 2))),
            ("reached", .b(value >= goal)), ("projected", .n(uRound(value, 2)))])
    }
    add("simple-interest") { input in
        let principal = uNum(input, "principal", 1000); let rate = uNum(input, "rate", 5); let years = uNum(input, "years", 3)
        let interest = principal * rate * years / 100
        return computedOutput([("principal", .n(principal)), ("rate", .n(rate)), ("years", .n(years)),
            ("interest", .n(uRound(interest, 2))), ("total", .n(uRound(principal + interest, 2)))])
    }
    add("sip-calculator") { input in
        let monthly = uNum(input, "monthly", 500); let rate = uNum(input, "rate", 12); let years = uNum(input, "years", 10)
        let future = uSip(monthly: monthly, annualRate: rate, years: years)
        let invested = monthly * years * 12
        return computedOutput([("monthly", .n(monthly)), ("rate", .n(rate)), ("years", .n(years)),
            ("invested", .n(uRound(invested, 2))), ("futureValue", .n(uRound(future, 2))),
            ("wealthGained", .n(uRound(future - invested, 2)))])
    }
    add("split-bill") { input in
        let bill = uNum(input, "bill", 120); let tipPercent = uNum(input, "tipPercent", 15)
        let people = max(1, Int(jsRoundHalfUp(uNum(input, "people", 3)))); let tax = uNum(input, "tax", 0)
        let tip = bill * tipPercent / 100; let total = bill + tax + tip
        return computedOutput([("bill", .n(bill)), ("tipPercent", .n(tipPercent)), ("people", .n(Double(people))),
            ("tax", .n(uRound(tax, 2))), ("tip", .n(uRound(tip, 2))), ("total", .n(uRound(total, 2))),
            ("perPerson", .n(uRound(total / Double(people), 2))),
            ("roundedPerPerson", .n(uRound(ceil(total / Double(people) * 100) / 100, 2)))])
    }
    add("tip-calculator") { input in
        let bill = uNum(input, "bill", 100); let percent = uNum(input, "percent", 15)
        let people = max(1, Int(jsRoundHalfUp(uNum(input, "people", 2))))
        let tip = bill * percent / 100; let total = bill + tip
        return computedOutput([("bill", .n(bill)), ("percent", .n(percent)), ("people", .n(Double(people))),
            ("tip", .n(uRound(tip, 2))), ("total", .n(uRound(total, 2))),
            ("perPerson", .n(uRound(total / Double(people), 2)))])
    }
    add("unit-price") { input in
        let raw = uHas(input, "items") ? uStr(input, "items", "") : (input.text ?? "")
        struct Row { var name: String; var price: Double; var quantity: Double; var unitPrice: Double }
        let rows: [Row] = raw.components(separatedBy: CharacterSet(charactersIn: "\n")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { line in
            let parts = line.components(separatedBy: CharacterSet(charactersIn: "|,")).map { $0.trimmingCharacters(in: .whitespaces) }
            let price = parts.count > 1 ? (Double(parts[1]) ?? 0) : 0
            let quantity = parts.count > 2 ? (Double(parts[2]) ?? 1) : 1
            let p = price == 0 ? 0 : price; let q = quantity == 0 ? 1 : quantity
            return Row(name: parts.first.flatMap { $0.isEmpty ? nil : $0 } ?? "Item", price: p, quantity: q, unitPrice: p / max(1e-9, q))
        }
        let best = rows.min(by: { $0.unitPrice < $1.unitPrice })
        let rowsJSON = "[" + rows.map { "{\"name\":\(uJSONString($0.name)),\"price\":\(jsonNum($0.price)),\"quantity\":\(jsonNum($0.quantity)),\"unitPrice\":\(jsonNum($0.unitPrice))}" }.joined(separator: ",") + "]"
        return computedOutput([("count", .n(Double(rows.count))), ("bestValue", .s(best?.name ?? "")), ("rows", .json(rowsJSON)), ("unit", .s(uStr(input, "unit", "g")))])
    }
    add("vat-calculator") { input in
        let amount = uNum(input, "amount", 100); let rate = uNum(input, "rate", 20)
        let mode = uHas(input, "vatMode") ? uStr(input, "vatMode", "add") : uStr(input, "mode", "add")
        if mode == "remove" {
            let net = amount / (1 + rate / 100)
            return computedOutput([("mode", .s(mode)), ("amount", .n(amount)), ("rate", .n(rate)),
                ("net", .n(uRound(net, 2))), ("tax", .n(uRound(amount - net, 2))), ("gross", .n(uRound(amount, 2)))])
        }
        let tax = amount * rate / 100
        return computedOutput([("mode", .s(mode)), ("amount", .n(amount)), ("rate", .n(rate)),
            ("net", .n(uRound(amount, 2))), ("tax", .n(uRound(tax, 2))), ("gross", .n(uRound(amount + tax, 2)))])
    }

    engines["compound-interest"] = USlugEngine(slug: slug) { input, _ in
        // Web dispatch uses option `mode`; catalog preset for this slug is mode=compound-interest.
        let mode = uStr(input, "mode", "")
        if mode != slug && !mode.isEmpty {
            if let target = engines[mode] { return try await target.run(input) }
            throw EngineError.unsupported(slug: mode, reason: "This tool is not available in the utilities package.")
        }
        return try compoundSelf(input)
    }
    return engines
}

func uJSONString(_ s: String) -> String {
    var out = "\""
    for ch in s {
        switch ch {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default: out.append(ch)
        }
    }
    return out + "\""
}
