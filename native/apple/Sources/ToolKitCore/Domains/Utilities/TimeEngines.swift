import Foundation

func timeEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func add(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) {
        engines[slug] = slugEngine(slug, body)
    }

    add("add-days") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "add-days")
        let date = try uParseDate(uStr(input, "date", uStr(input, "dateText", "")), tz: tz, now: now, slug: "add-days")
        let days = Int(jsRoundHalfUp(uNum(input, "days", 7)))
        let result = uAddDays(date, days, tz: tz)
        return computedOutput([("date", .s(uISODate(date))), ("days", .n(Double(days))),
            ("result", .s(uISODate(result))), ("weekday", .s(uWeekdayLong(result, tz: tz))),
            ("weeks", .n(uRound(Double(days) / 7, 4)))])
    }

    add("countdown-timer") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "countdown-timer")
        let target = try uParseDate(uStr(input, "date", ""), tz: tz, now: now, slug: "countdown-timer")
        let ms = target.timeIntervalSince(now) * 1000
        let parts = uDiffCalendar(now, target, tz: tz)
        return computedOutput([("target", .s(uISODateTime(target))), ("now", .s(uISODateTime(now))),
            ("milliseconds", .n(uRound(ms, 0))), ("seconds", .n(uRound(ms / 1000, 3))),
            ("minutes", .n(uRound(ms / 60000, 4))), ("hours", .n(uRound(ms / 3600000, 5))),
            ("days", .n(Double(parts.days))), ("finished", .b(ms <= 0)),
            ("label", .s(ms <= 0 ? "Target has passed" : "In \(parts.days) days"))])
    }

    add("date-difference") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "date-difference")
        let from = try uParseDate(uStr(input, "from", ""), tz: tz, now: now, slug: "date-difference")
        let to = try uParseDate(uStr(input, "to", ""), tz: tz, now: now, slug: "date-difference")
        let diff = uDiffCalendar(from, to, tz: tz)
        return computedOutput([("from", .s(uISODate(from))), ("to", .s(uISODate(to))),
            ("days", .n(Double(diff.days))), ("weeks", .n(Double(diff.weeks))),
            ("months", .n(Double(diff.months))), ("years", .n(Double(diff.years))),
            ("weekdays", .n(Double(uWorkingDays(from, to, tz: tz)))),
            ("totalHours", .n(uRound(to.timeIntervalSince(from) / 3600, 4)))])
    }

    add("duration-calculator") { input in
        var values = uList(input, "durations")
        if values.isEmpty { values = [input.text ?? "", uStr(input, "second", "")].filter { !$0.isEmpty } }
        if values.isEmpty { throw invalid("duration-calculator", "Enter durations such as 1h 30m.") }
        let total = try values.reduce(0.0) { $0 + (try uParseDuration($1, slug: "duration-calculator")) }
        return computedOutput([("inputs", .arr(values.map(UVal.s))), ("totalMilliseconds", .n(uRound(total, 0))),
            ("formatted", .s(uFormatDuration(total, compact: true))),
            ("iso8601", .s("PT\(jsDisplayNumber(total / 1000))S")),
            ("hours", .n(uRound(total / 3600000, 6))), ("minutes", .n(uRound(total / 60000, 6)))])
    }

    add("iso-8601-formatter") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "iso-8601-formatter")
        let raw = uHas(input, "date") ? uStr(input, "date", "") : (input.text?.isEmpty == false ? input.text! : uISODateTime(now))
        let date = try uParseDate(raw, tz: tz, now: now, slug: "iso-8601-formatter")
        let rfc = DateFormatter(); rfc.locale = Locale(identifier: "en_US_POSIX"); rfc.timeZone = TimeZone(secondsFromGMT: 0)
        rfc.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let loc = DateFormatter(); loc.locale = Locale(identifier: "en_US"); loc.timeZone = tz
        loc.dateFormat = "M/d/yyyy, h:mm:ss a"
        return computedOutput([("iso", .s(uISODateTime(date))), ("dateOnly", .s(uISODate(date))),
            ("rfc2822", .s(rfc.string(from: date))), ("unixSeconds", .n(floor(date.timeIntervalSince1970))),
            ("unixMilliseconds", .n(uEpochMs(date))), ("locale", .s(loc.string(from: date)))])
    }

    add("relative-time") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "relative-time")
        let date = try uParseDate(uStr(input, "date", ""), tz: tz, now: now, slug: "relative-time")
        return computedOutput([("date", .s(uISODateTime(date))), ("now", .s(uISODateTime(now))),
            ("relative", .s(uRelativeTime(date, now: now))),
            ("days", .n(uRound(date.timeIntervalSince(now) / 86400, 4)))])
    }

    add("week-number") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "week-number")
        let date = try uParseDate(uStr(input, "date", ""), tz: tz, now: now, slug: "week-number")
        let info = uIsoWeek(date, tz: tz)
        let cal = uCalendar(tz)
        return computedOutput([("date", .s(uISODate(date))), ("isoWeek", .n(Double(info.week))),
            ("isoYear", .n(Double(info.year))), ("isoDate", .s(info.isoDate)),
            ("dayOfYear", .n(Double(uDayOfYear(date, tz: tz)))), ("weekday", .s(uWeekdayLong(date, tz: tz))),
            ("quarter", .n(Double((cal.component(.month, from: date) - 1) / 3 + 1)))])
    }

    add("working-days") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "working-days")
        let from = try uParseDate(uStr(input, "from", ""), tz: tz, now: now, slug: "working-days")
        let to = try uParseDate(uStr(input, "to", ""), tz: tz, now: now, slug: "working-days")
        let holidays = uList(input, "holidays")
        let business = uWorkingDays(from, to, holidays: holidays, tz: tz)
        let calendarDays = uDiffCalendar(from, to, tz: tz).days
        return computedOutput([("from", .s(uISODate(from))), ("to", .s(uISODate(to))),
            ("businessDays", .n(Double(business))), ("calendarDays", .n(Double(calendarDays))),
            ("weekendDays", .n(Double(abs(calendarDays) - business))), ("holidaysApplied", .n(Double(holidays.count)))])
    }

    add("world-clock") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "world-clock")
        var zones = uList(input, "zones")
        if zones.isEmpty { zones = ["UTC", "America/New_York", "America/Los_Angeles", "Europe/London", "Europe/Berlin", "Asia/Kolkata", "Asia/Tokyo", "Australia/Sydney"] }
        var clocks: [String] = []
        for zone in zones {
            guard let zoneTz = TimeZone(identifier: zone) else { continue }
            let cal = uCalendar(zoneTz)
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
            var utcCal = Calendar(identifier: .gregorian); utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
            var comps = DateComponents(); comps.year = c.year; comps.month = c.month; comps.day = c.day; comps.hour = c.hour; comps.minute = c.minute; comps.second = c.second
            let asUtc = utcCal.date(from: comps) ?? now
            let offset = jsRoundHalfUp((asUtc.timeIntervalSince(now) / 60) / 60) * 60
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.timeZone = zoneTz
            f.dateFormat = "EEE, MMM d, h:mm:ss a"
            clocks.append("{\"zone\":\(uJSONString(zone)),\"time\":\(uJSONString(f.string(from: now))),\"offsetMinutes\":\(jsonNum(offset))}")
        }
        return computedOutput([("generatedAt", .s(uISODateTime(now))), ("clocks", .json("[" + clocks.joined(separator: ",") + "]"))])
    }

    let selfBody: @Sendable (ToolInput) throws -> ToolOutput = { input in
        let values = uNumbersFromText(input.text ?? "")
        let hours = uNum(input, "hours", values.count > 0 ? values[0] : 1)
        let minutes = uNum(input, "minutes", values.count > 1 ? values[1] : 30)
        let seconds = uNum(input, "seconds", values.count > 2 ? values[2] : 0)
        let operation = uStr(input, "operation", "add")
        let sign = operation == "subtract" ? -1.0 : 1.0
        let totalSeconds = (hours * 3600 + minutes * 60 + seconds) * sign
        let absV = abs(totalSeconds)
        let formatted = "\(sign < 0 ? "-" : "")\(String(format: "%02d", Int(floor(absV / 3600)))):\(String(format: "%02d", Int(floor(absV.truncatingRemainder(dividingBy: 3600) / 60)))):\(String(format: "%02d", Int(absV.truncatingRemainder(dividingBy: 60))))"
        // Web pads seconds with padStart on the raw float remainder; integer inputs are the norm.
        return computedOutput([("hours", .n(hours)), ("minutes", .n(minutes)), ("seconds", .n(seconds)),
            ("operation", .s(operation)), ("totalSeconds", .n(uRound(totalSeconds, 3))),
            ("totalMinutes", .n(uRound(totalSeconds / 60, 6))), ("formatted", .s(formatted))])
    }

    engines["time-calculator"] = USlugEngine(slug: "time-calculator") { input, _ in
        let mode = uStr(input, "mode", "")
        if mode != "time-calculator" && !mode.isEmpty, let target = engines[mode] { return try await target.run(input) }
        return try selfBody(input)
    }

    // timezone-converter (web: developer/helpers/shared.ts)
    add("timezone-converter") { input in
        let raw = uStr(input, "time", (input.text ?? "")).trimmingCharacters(in: .whitespaces)
        var zones = uList(input, "zones")
        if zones.isEmpty { zones = ["UTC", "Asia/Kolkata", "America/New_York", "Europe/London"] }
        // Naive wall times are read in the first zone; zoned/offset strings parse as absolute instants.
        let firstTz = TimeZone(identifier: zones.first ?? "UTC") ?? TimeZone.current
        let date = try uParseDate(raw, tz: firstTz, now: Date(), slug: "timezone-converter")
        if !raw.isEmpty && date == Date() { /* unreachable guard */ }
        struct Row { var zone: String; var local: String; var iso: String }
        var rows: [Row] = []
        for zone in zones {
            guard let zoneTz = TimeZone(identifier: zone) else {
                rows.append(Row(zone: zone, local: "Unknown time zone", iso: "Unknown time zone"))
                continue
            }
            let full = DateFormatter(); full.locale = Locale(identifier: "en_US"); full.timeZone = zoneTz
            full.dateFormat = "EEEE, MMMM d, yyyy 'at' h:mm:ss a"
            let sv = DateFormatter(); sv.locale = Locale(identifier: "en_US_POSIX"); sv.timeZone = zoneTz
            sv.dateFormat = "yyyy-MM-dd HH:mm:ss"
            rows.append(Row(zone: zone, local: full.string(from: date), iso: sv.string(from: date)))
        }
        let text = rows.map { "\($0.zone): \($0.local)" }.joined(separator: "\n")
        let json = "{\"source\":\(uJSONString(uISODateTime(date))),\"zones\":[" + rows.map { "{\"zone\":\(uJSONString($0.zone)),\"local\":\(uJSONString($0.local)),\"iso\":\(uJSONString($0.iso))}" }.joined(separator: ",") + "]}"
        var out = computedOutput([("source", .s(uISODateTime(date))), ("zones", .json(json))])
        out.text = text
        out.preview = .text(text)
        return out
    }
    return engines
}

func timerEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func add(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) {
        engines[slug] = slugEngine(slug, body)
    }

    add("stopwatch") { input in
        var laps = uList(input, "laps").compactMap { Double($0) }.filter { $0.isFinite }
        if laps.isEmpty { laps = uNumbersFromText(input.text ?? "") }
        let elapsedMs = uNum(input, "elapsedMs", laps.last ?? 0)
        let intervals: [Double] = laps.enumerated().map { idx, lap in lap - (idx > 0 ? laps[idx - 1] : 0) }
        var rows: [(String, UVal)] = [("elapsedMs", .n(elapsedMs)), ("laps", .n(Double(laps.count))),
            ("lapTimes", .arr(laps.map(UVal.n))), ("intervals", .arr(intervals.map(UVal.n))),
            ("formatted", .s(uFormatDuration(elapsedMs)))]
        if let f = intervals.min() { rows.append(("fastest", .n(f))) }
        if let s = intervals.max() { rows.append(("slowest", .n(s))) }
        return computedOutput(rows)
    }

    add("timer") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "timer")
        let minutes = uNum(input, "minutes", 5); let seconds = uNum(input, "seconds", 0)
        let durationMs = (minutes * 60 + seconds) * 1000
        return computedOutput([("minutes", .n(minutes)), ("seconds", .n(seconds)), ("durationMs", .n(durationMs)),
            ("startedAt", .s(uISODateTime(now))), ("endsAt", .s(uISODateTime(now.addingTimeInterval(durationMs / 1000)))),
            ("alarm", .b(uHas(input, "alarm") ? uBool(input, "alarm", true) : true)),
            ("formatted", .s(uFormatDuration(durationMs)))])
    }

    add("pomodoro-timer") { input in
        let tz = uTimeZone(input); let now = try uNow(input, tz: tz, slug: "pomodoro-timer")
        let focus = uNum(input, "focus", 25); let shortBreak = uNum(input, "shortBreak", 5); let longBreak = uNum(input, "longBreak", 15)
        let cycles = max(1, min(20, Int(jsRoundHalfUp(uNum(input, "cycles", 4)))))
        var cursor = now
        var sessions: [String] = []
        for i in 1...cycles {
            sessions.append("{\"kind\":\"focus\",\"minutes\":\(jsonNum(focus)),\"startsAt\":\(uJSONString(uISODateTime(cursor))),\"endsAt\":\(uJSONString(uISODateTime(cursor.addingTimeInterval(focus * 60))))}")
            cursor = cursor.addingTimeInterval(focus * 60)
            let isLong = i % cycles == 0
            let breakMinutes = isLong ? longBreak : shortBreak
            sessions.append("{\"kind\":\(uJSONString(isLong ? "long break" : "short break")),\"minutes\":\(jsonNum(breakMinutes)),\"startsAt\":\(uJSONString(uISODateTime(cursor))),\"endsAt\":\(uJSONString(uISODateTime(cursor.addingTimeInterval(breakMinutes * 60))))}")
            cursor = cursor.addingTimeInterval(breakMinutes * 60)
        }
        return computedOutput([("focus", .n(focus)), ("shortBreak", .n(shortBreak)), ("longBreak", .n(longBreak)),
            ("cycles", .n(Double(cycles))), ("totalMinutes", .n(uRound(cursor.timeIntervalSince(now) / 60, 2))),
            ("sessions", .json("[" + sessions.joined(separator: ",") + "]"))])
    }

    engines["stopwatch"] = engines["stopwatch"] // replaced below with mode dispatch
    let selfEngine = engines["stopwatch"]!
    engines["stopwatch"] = USlugEngine(slug: "stopwatch") { input, _ in
        let mode = uStr(input, "mode", "")
        if mode == "timer", let t = engines["timer"] { return try await t.run(input) }
        if mode == "pomodoro", let t = engines["pomodoro-timer"] { return try await t.run(input) }
        return try await selfEngine.run(input)
    }
    return engines
}
