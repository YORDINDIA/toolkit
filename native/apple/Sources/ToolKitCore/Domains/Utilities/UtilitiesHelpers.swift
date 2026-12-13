import Foundation

// Mirrors of web helpers/core.ts, finance.ts, dates.ts, units.ts, words.ts.
enum UVal {
    case n(Double)
    case s(String)
    case b(Bool)
    case arr([UVal])
    case json(String)
}

struct USlugEngine: ToolEngine {
    let slug: String
    let body: @Sendable (ToolInput, ProgressSink) async throws -> ToolOutput
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try await body(input, progress)
    }
}

func slugEngine(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) -> any ToolEngine {
    USlugEngine(slug: slug) { input, _ in try body(input) }
}

func invalid(_ slug: String, _ message: String) -> EngineError { .invalidInput(slug: slug, message: message) }

func jsRoundHalfUp(_ x: Double) -> Double {
    if !x.isFinite { return x }
    return floor(x + 0.5)
}

/// Web round(): Math.round((value + EPSILON) * scale) / scale, digits clamped 0...12.
func uRound(_ value: Double, _ digits: Int = 6) -> Double {
    if !value.isFinite { return value }
    let d = max(0, min(12, digits))
    let scale = pow(10.0, Double(d))
    return jsRoundHalfUp((value + 2.220446049250313e-16) * scale) / scale
}

func jsExpString(_ x: Double) -> String {
    // JS Number#toString falls back to exponential outside [1e-6, 1e21).
    var s = String(describing: x) // e.g. "1e-07", "1.5e+21"
    if let eIdx = s.firstIndex(of: "e") {
        let mantissa = String(s[..<eIdx])
        var exp = String(s[s.index(after: eIdx)...])
        var sign = "+"
        if exp.hasPrefix("+") { exp.removeFirst() }
        else if exp.hasPrefix("-") { sign = "-"; exp.removeFirst() }
        while exp.count > 1 && exp.hasPrefix("0") { exp.removeFirst() }
        s = mantissa + "e" + sign + exp
    }
    return s
}

/// JS Number toString for a value already rounded for display (toFixed(8) trim).
func jsDisplayNumber(_ v: Double) -> String {
    if v.isNaN { return "NaN" }
    if v.isInfinite { return v > 0 ? "Infinity" : "-Infinity" }
    if v != 0 && (abs(v) >= 1e21 || abs(v) < 1e-6) { return jsExpString(v) }
    var s = String(format: "%.8f", v)
    if s.contains(".") {
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
    }
    if s == "-0" { s = "0" }
    return s
}

/// JS (x).toExponential(6)
func jsToExponential6(_ v: Double) -> String {
    if !v.isFinite || v == 0 { return jsDisplayNumber(v) }
    let raw = String(format: "%.6e", v) // "-1.234568e+06"
    guard let eIdx = raw.firstIndex(of: "e") else { return raw }
    let mantissa = String(raw[..<eIdx])
    var exp = String(raw[raw.index(after: eIdx)...])
    var sign = "+"
    if exp.hasPrefix("+") { exp.removeFirst() }
    else if exp.hasPrefix("-") { sign = "-"; exp.removeFirst() }
    while exp.count > 1 && exp.hasPrefix("0") { exp.removeFirst() }
    return mantissa + "e" + sign + exp
}

func uDisplay(_ v: UVal) -> String {
    switch v {
    case .n(let x): return jsDisplayNumber(x)
    case .s(let s): return s
    case .b(let b): return b ? "true" : "false"
    case .json(let s): return s
    case .arr(let items):
        let shown = items.prefix(20).map(uDisplay).joined(separator: ", ")
        return shown + (items.count > 20 ? " … (+\(items.count - 20))" : "")
    }
}

func uTitleCase(_ key: String) -> String {
    var out = ""
    for ch in key {
        if ch.isUppercase { out += " " }
        out.append(ch)
    }
    if let first = out.first {
        out = first.uppercased() + String(out.dropFirst())
    }
    return out
}

func computedOutput(_ rows: [(String, UVal)]) -> ToolOutput {
    var metadata: [String: MetadataValue] = [:]
    var lines: [String] = []
    for (key, value) in rows {
        lines.append("\(uTitleCase(key)): \(uDisplay(value))")
        switch value {
        case .n(let x): metadata[key] = .number(x)
        case .s(let s): metadata[key] = .string(s)
        case .b(let b): metadata[key] = .bool(b)
        default: break
        }
    }
    let text = lines.joined(separator: "\n")
    return ToolOutput(text: text, preview: .text(text), metadata: metadata)
}

func jsonNum(_ v: Double) -> String { jsDisplayNumber(v) }

// MARK: - Option access mirroring web helpers (num/str/bool/list)

func uNum(_ input: ToolInput, _ key: String, _ fallback: Double) -> Double {
    guard let raw = input.options.values[key], let d = raw.doubleValue, d.isFinite else { return fallback }
    return d
}

func uHas(_ input: ToolInput, _ key: String) -> Bool { input.options.values[key] != nil }

func uStr(_ input: ToolInput, _ key: String, _ fallback: String = "") -> String {
    guard let raw = input.options.values[key] else { return fallback }
    switch raw {
    case .string(let s): return s
    case .number(let d): return raw.stringValue ?? String(d)
    case .bool(let b): return b ? "true" : "false"
    case .list(let items): return items.map { $0 }.joined(separator: ", ")
    }
}

func uBool(_ input: ToolInput, _ key: String, _ fallback: Bool = false) -> Bool {
    guard let raw = input.options.values[key] else { return fallback }
    return raw.boolValue ?? fallback
}

func uList(_ input: ToolInput, _ key: String) -> [String] {
    guard let raw = input.options.values[key] else { return [] }
    switch raw {
    case .list(let items): return items
    case .string(let s):
        guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return s.components(separatedBy: CharacterSet(charactersIn: "\n,;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    default: return []
    }
}

func uNumbersFromText(_ text: String) -> [Double] {
    guard let re = try? NSRegularExpression(pattern: "-?\\d*\\.?\\d+(?:e[+-]?\\d+)?", options: [.caseInsensitive]) else { return [] }
    let ns = text as NSString
    return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
        let s = ns.substring(with: $0.range)
        guard let d = Double(s), d.isFinite else { return nil }
        return d
    }
}

// MARK: - Finance helpers (finance.ts)

func uPmt(principal: Double, annualRate: Double, periods: Double, slug: String) throws -> Double {
    if periods <= 0 { throw invalid(slug, "Term must be greater than zero.") }
    let r = annualRate / 100 / 12
    if abs(r) < 1e-12 { return principal / periods }
    return (principal * r) / (1 - pow(1 + r, -periods))
}

struct AmortRow { var period: Int; var payment: Double; var principal: Double; var interest: Double; var balance: Double }

func uAmortization(principal: Double, annualRate: Double, years: Double, slug: String) throws -> [AmortRow] {
    let periods = max(1, Int(jsRoundHalfUp(years * 12)))
    let monthly = try uPmt(principal: principal, annualRate: annualRate, periods: Double(periods), slug: slug)
    let r = annualRate / 100 / 12
    var balance = principal
    var rows: [AmortRow] = []
    for i in 1...periods {
        let interest = balance * r
        let principalPart = monthly - interest
        balance = max(0, balance - principalPart)
        rows.append(AmortRow(period: i, payment: monthly, principal: principalPart, interest: interest, balance: balance))
    }
    return rows
}

func firstYearJSON(_ rows: [AmortRow]) -> UVal {
    let items = rows.prefix(12).map { row in
        "{\"month\":\(row.period),\"principal\":\(jsonNum(uRound(row.principal, 2))),\"interest\":\(jsonNum(uRound(row.interest, 2))),\"balance\":\(jsonNum(uRound(row.balance, 2)))}"
    }
    return .json("[" + items.joined(separator: ",") + "]")
}

func uCompound(principal: Double, rate: Double, years: Double, compoundsPerYear: Double = 12, contribution: Double = 0) -> Double {
    let n = max(1.0, compoundsPerYear)
    let r = rate / 100 / n
    let periods = max(0, Int(jsRoundHalfUp(years * n)))
    var value = principal
    for _ in 0..<periods { value = value * (1 + r) + contribution }
    return value
}

func uSip(monthly: Double, annualRate: Double, years: Double) -> Double {
    let r = annualRate / 100 / 12
    let n = Double(max(1, Int(jsRoundHalfUp(years * 12))))
    if abs(r) < 1e-12 { return monthly * n }
    return monthly * (((1 + r).power(n) - 1) / r) * (1 + r)
}

func uCagr(begin: Double, end: Double, years: Double, slug: String) throws -> Double {
    if begin <= 0 || years <= 0 { throw invalid(slug, "Starting value and years must be positive.") }
    return (pow(end / begin, 1 / years) - 1) * 100
}

extension Double {
    func power(_ e: Double) -> Double { pow(self, e) }
    var isIntegerValue: Bool { isFinite && truncatingRemainder(dividingBy: 1) == 0 }
}

// MARK: - Words helpers (words.ts)

let uOnes = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
let uTens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
let uScales = ["", "thousand", "million", "billion", "trillion", "quadrillion", "quintillion", "sextillion", "septillion"]

func uUnderThousand(_ input: Int) -> String {
    var n = input
    var parts: [String] = []
    if n >= 100 {
        parts.append("\(uOnes[n / 100]) hundred")
        n %= 100
    }
    if n >= 20 {
        parts.append(uTens[n / 10] + (n % 10 != 0 ? "-\(uOnes[n % 10])" : ""))
    } else if n > 0 {
        parts.append(uOnes[n])
    }
    return parts.joined(separator: " ")
}

func uNumberToWords(_ value: Double, slug: String) throws -> String {
    if !value.isFinite { throw invalid(slug, "Enter a finite number.") }
    let negative = value < 0
    var n = Int(floor(abs(value)))
    if n == 0 { return "zero" }
    var groups: [Int] = []
    while n > 0 {
        groups.append(n % 1000)
        n = n / 1000
    }
    var words = groups.enumerated().compactMap { index, group -> String? in
        guard group != 0 else { return nil }
        return "\(uUnderThousand(group)) \(uScales[index])".trimmingCharacters(in: .whitespaces)
    }.reversed().joined(separator: " ")
    let fraction = abs(value).truncatingRemainder(dividingBy: 1)
    if fraction != 0 {
        var frac = String(format: "%.10f", fraction)
        while frac.hasSuffix("0") { frac.removeLast() }
        // slice(2) after "0." in web
        let digits = frac.dropFirst(2)
        let dec = digits.map { uOnes[Int(String($0)) ?? 0] }.joined(separator: " ")
        words += " point " + dec
    }
    return "\(negative ? "negative " : "")\(words)"
}

func uAmountInWords(_ value: Double, currency: String = "USD", slug: String) throws -> String {
    let dollars = Int(floor(abs(value)))
    let cents = Int(jsRoundHalfUp((abs(value) - Double(dollars)) * 100))
    let major = "\(try uNumberToWords(Double(dollars), slug: slug)) \(dollars == 1 ? currency : "\(currency)s")"
    let minor = cents > 0 ? " and \(try uNumberToWords(Double(cents), slug: slug)) cents" : " exactly"
    return "\(value < 0 ? "Minus " : "")\(major)\(minor)"
}

let uRomanTable: [(Int, String)] = [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]

func uToRoman(_ n: Int, slug: String) throws -> String {
    guard Double(n).isIntegerValue, n >= 1, n <= 3999 else { throw invalid(slug, "Roman numerals are supported from 1 to 3999.") }
    var out = ""
    var value = n
    for (amount, symbol) in uRomanTable {
        while value >= amount { out += symbol; value -= amount }
    }
    return out
}

func uFromRoman(_ text: String, slug: String) throws -> Int {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if clean.isEmpty { throw invalid(slug, "Enter a Roman numeral.") }
    func valueOf(_ ch: Character) throws -> Int {
        for (amount, symbol) in uRomanTable where symbol.count == 1 && symbol.first == ch { return amount }
        throw invalid(slug, "Invalid Roman character: \(ch)")
    }
    var total = 0
    let chars = Array(clean)
    for i in chars.indices {
        let current = try valueOf(chars[i])
        let next = i + 1 < chars.count ? (try? valueOf(chars[i + 1])) ?? 0 : 0
        total += current < next ? -current : current
    }
    return total
}

// MARK: - Date helpers (dates.ts)

func uTimeZone(_ input: ToolInput) -> TimeZone {
    let raw = uStr(input, "timeZone", uStr(input, "timezone", ""))
    if !raw.isEmpty, let tz = TimeZone(identifier: raw) { return tz }
    return TimeZone.current
}

func uCalendar(_ tz: TimeZone) -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    cal.locale = Locale(identifier: "en_US")
    return cal
}

func uParseDate(_ rawValue: String, tz: TimeZone, now: Date, slug: String) throws -> Date {
    let text = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return now }
    if text.allSatisfy({ $0.isNumber }), let n = Double(text) {
        return Date(timeIntervalSince1970: n < 1e12 ? n : n / 1000)
    }
    let isoFull = ISO8601DateFormatter()
    isoFull.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = isoFull.date(from: text) { return d }
    let isoPlain = ISO8601DateFormatter()
    isoPlain.formatOptions = [.withInternetDateTime]
    if let d = isoPlain.date(from: text) { return d }
    let uw = text.replacingOccurrences(of: " ", with: "T")
    if let d = isoFull.date(from: uw) { return d }
    if let d = isoPlain.date(from: uw) { return d }
    let patterns = ["yyyy-MM-dd", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS",
                    "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd", "MM/dd/yyyy HH:mm:ss", "MM/dd/yyyy"]
    for pattern in patterns {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = pattern
        if let d = f.date(from: text) { return d }
    }
    throw invalid(slug, "Invalid date: \(text)")
}

func uNow(_ input: ToolInput, tz: TimeZone, slug: String) throws -> Date {
    for key in ["now", "nowISO", "nowDate"] where uHas(input, key) {
        return try uParseDate(uStr(input, key, ""), tz: tz, now: Date(), slug: slug)
    }
    return Date()
}

func uISODate(_ d: Date) -> String {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

func uISODateTime(_ d: Date) -> String {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    return f.string(from: d)
}

/// epoch ms as Double integer for unixMilliseconds display.
func uEpochMs(_ d: Date) -> Double { (d.timeIntervalSince1970 * 1000).rounded(.down) }

func uDateString(_ text: String, input: ToolInput, tz: TimeZone, now: Date, slug: String) throws -> Date {
    try uParseDate(text, tz: tz, now: now, slug: slug)
}

func uKeyDate(_ input: ToolInput, _ key: String, tz: TimeZone, now: Date, slug: String) throws -> Date {
    try uParseDate(uStr(input, key, ""), tz: tz, now: now, slug: slug)
}

func floorDivDays(_ ms: Double) -> Int { Int(floor(ms / 86400000)) }

func uDiffCalendar(_ a: Date, _ b: Date, tz: TimeZone) -> (days: Int, weeks: Int, months: Int, years: Int) {
    let cal = uCalendar(tz)
    let ms = b.timeIntervalSince(a) * 1000
    let days = floorDivDays(ms)
    let ac = cal.dateComponents([.year, .month, .day], from: a)
    let bc = cal.dateComponents([.year, .month, .day], from: b)
    var months = (bc.year! - ac.year!) * 12 + (bc.month! - ac.month!)
    if bc.day! < ac.day! { months -= 1 }
    var years = bc.year! - ac.year!
    if bc.month! < ac.month! || (bc.month! == ac.month! && bc.day! < ac.day!) { years -= 1 }
    return (days, days / 7, months, years)
}

func uAddDays(_ date: Date, _ days: Int, tz: TimeZone) -> Date {
    uCalendar(tz).date(byAdding: .day, value: days, to: date) ?? date
}

func uWorkingDays(_ a: Date, _ b: Date, holidays: [String] = [], tz: TimeZone) -> Int {
    let cal = uCalendar(tz)
    let holidaySet = Set(holidays.map { String($0.prefix(10)) })
    var start = cal.startOfDay(for: min(a, b))
    let end = cal.startOfDay(for: max(a, b))
    var count = 0
    while start <= end {
        let weekday = cal.component(.weekday, from: start) // 1=Sun .. 7=Sat
        if weekday != 1 && weekday != 7 && !holidaySet.contains(uISODateIn(start, tz)) { count += 1 }
        guard let next = cal.date(byAdding: .day, value: 1, to: start) else { break }
        start = next
    }
    return count
}

func uISODateIn(_ d: Date, _ tz: TimeZone) -> String {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = tz
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

func uWeekdayLong(_ d: Date, tz: TimeZone) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US")
    f.timeZone = tz
    f.dateFormat = "EEEE"
    return f.string(from: d)
}

func uIsoWeek(_ date: Date, tz: TimeZone) -> (week: Int, year: Int, isoDate: String) {
    let cal = uCalendar(tz)
    let c = cal.dateComponents([.year, .month, .day], from: date)
    var utcCal = Calendar(identifier: .gregorian)
    utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
    var comps = DateComponents()
    comps.year = c.year; comps.month = c.month; comps.day = c.day
    var target = utcCal.date(from: comps)!
    var day = utcCal.component(.weekday, from: target) - 1 // JS getUTCDay Sun=0
    if day == 0 { day = 7 }
    target = utcCal.date(byAdding: .day, value: 4 - day, to: target)!
    let year = utcCal.component(.year, from: target)
    var startComps = DateComponents(); startComps.year = year; startComps.month = 1; startComps.day = 1
    let yearStart = utcCal.date(from: startComps)!
    let week = Int(ceil(((target.timeIntervalSince(yearStart) / 86400) + 1) / 7))
    let dayNum = utcCal.component(.weekday, from: utcCal.date(from: { () -> DateComponents in var cc = DateComponents(); cc.year = c.year; cc.month = c.month; cc.day = c.day; return cc }())!) - 1
    let isoDay = dayNum == 0 ? 7 : dayNum
    return (week, year, "\(year)-W\(String(format: "%02d", week))-\(isoDay)")
}

func uDayOfYear(_ date: Date, tz: TimeZone) -> Int {
    uCalendar(tz).ordinality(of: .day, in: .year, for: date) ?? 0
}

func uRelativeTime(_ date: Date, now: Date) -> String {
    let delta = date.timeIntervalSince(now) * 1000
    let absDelta = abs(delta)
    let units: [(Double, String)] = [(31536000000, "year"), (2592000000, "month"), (604800000, "week"), (86400000, "day"), (3600000, "hour"), (60000, "minute"), (1000, "second")]
    for (size, name) in units where absDelta >= size {
        let n = Int(floor(absDelta / size))
        let word = n == 1 ? name : "\(name)s"
        return delta >= 0 ? "in \(n) \(word)" : "\(n) \(word) ago"
    }
    return "just now"
}

func uParseDuration(_ text: String, slug: String) throws -> Double {
    // clock form H:MM:SS[.fff] or MM:SS
    if let m = uClockMatch(text) { return m }
    let factors: [String: Double] = [
        "d": 86400000, "day": 86400000, "days": 86400000,
        "h": 3600000, "hr": 3600000, "hrs": 3600000, "hour": 3600000, "hours": 3600000,
        "m": 60000, "min": 60000, "mins": 60000, "minute": 60000, "minutes": 60000,
        "s": 1000, "sec": 1000, "secs": 1000, "second": 1000, "seconds": 1000, "ms": 1,
    ]
    guard let re = try? NSRegularExpression(pattern: "(-?\\d*\\.?\\d+)\\s*(d|days?|h|hrs?|hours?|m|mins?|minutes?|s|secs?|seconds?|ms)\\b", options: [.caseInsensitive]) else {
        throw invalid(slug, "Enter a duration such as 1h 30m or 01:30:00.")
    }
    let ns = text as NSString
    var total = 0.0
    var found = false
    for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        let value = Double(ns.substring(with: m.range(at: 1))) ?? 0
        let unit = ns.substring(with: m.range(at: 2)).lowercased()
        total += value * (factors[unit] ?? 0)
        found = true
    }
    if !found { throw invalid(slug, "Enter a duration such as 1h 30m or 01:30:00.") }
    return total
}

func uClockMatch(_ text: String) -> Double? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard let re = try? NSRegularExpression(pattern: "^(?:(\\d+):)?(\\d{1,2}):(\\d{1,2}(?:\\.\\d+)?)$") else { return nil }
    let ns = trimmed as NSString
    guard let m = re.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { return nil }
    func group(_ i: Int) -> Double {
        guard m.range(at: i).location != NSNotFound else { return 0 }
        return Double(ns.substring(with: m.range(at: i))) ?? 0
    }
    return (group(1) * 3600 + group(2) * 60 + group(3)) * 1000
}

func uFormatDuration(_ ms: Double, compact: Bool = false) -> String {
    if !ms.isFinite { return "—" }
    let sign = ms < 0 ? "-" : ""
    var t = abs(floor(ms))
    let days = Int(t / 86400000); t -= Double(days) * 86400000
    let hours = Int(t / 3600000); t -= Double(hours) * 3600000
    let minutes = Int(t / 60000); t -= Double(minutes) * 60000
    let seconds = Int(t / 1000)
    let millis = Int(floor(abs(ms).truncatingRemainder(dividingBy: 1000)))
    if compact {
        var parts: [String] = []
        if days > 0 { parts.append("\(days)d") }
        if hours > 0 { parts.append("\(hours)h") }
        if minutes > 0 { parts.append("\(minutes)m") }
        if seconds > 0 { parts.append("\(seconds)s") }
        return parts.isEmpty ? "0s" : parts.joined(separator: " ")
    }
    let hourField = days > 0 ? days * 24 + hours : hours
    return "\(sign)\(String(format: "%02d", hourField)):\(String(format: "%02d", minutes)):\(String(format: "%02d", seconds)).\(String(format: "%03d", millis))"
}

// MARK: - Unit tables (helpers/units.ts)

func convertFactor(_ value: Double, _ from: String, _ to: String, _ table: [String: Double], slug: String) throws -> Double {
    guard let a = table[from] else { throw invalid(slug, "Unsupported unit \"\(from)\".") }
    guard let b = table[to] else { throw invalid(slug, "Unsupported unit \"\(to)\".") }
    return (value * a) / b
}

func convertTemperature(_ value: Double, _ from: String, _ to: String, slug: String) throws -> Double {
    func toCelsius(_ v: Double) -> Double? {
        switch from { case "c": return v; case "f": return (v - 32) * 5 / 9; case "k": return v - 273.15; case "r": return v / 1.8 - 273.15; default: return nil }
    }
    func fromCelsius(_ v: Double) -> Double? {
        switch to { case "c": return v; case "f": return v * 9 / 5 + 32; case "k": return v + 273.15; case "r": return (v + 273.15) * 1.8; default: return nil }
    }
    guard let c = toCelsius(value), let out = fromCelsius(c) else { throw invalid(slug, "Unsupported temperature unit.") }
    return out
}

extension Array where Element == UVal {
    var numbersDoubles: [Double] { compactMap { if case .n(let d) = $0 { return d }; return nil } }
}
