import Foundation

func randomEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func add(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) {
        engines[slug] = slugEngine(slug, body)
    }
    func clampInt(_ v: Double, _ lo: Int, _ hi: Int) -> Int { max(lo, min(hi, Int(jsRoundHalfUp(v)))) }

    add("dice-roller") { input in
        let sides = clampInt(uNum(input, "sides", 6), 2, 100)
        let count = clampInt(uNum(input, "count", 1), 1, 100)
        let mode = uStr(input, "diceMode", uStr(input, "modeValue", "dice"))
        if mode == "coin" {
            let flips = (0..<count).map { _ in Bool.random() ? "Heads" : "Tails" }
            return computedOutput([("mode", .s("coin")), ("count", .n(Double(count))),
                ("flips", .arr(flips.map(UVal.s))),
                ("heads", .n(Double(flips.filter { $0 == "Heads" }.count))),
                ("tails", .n(Double(flips.filter { $0 == "Tails" }.count)))])
        }
        let rolls = (0..<count).map { _ in Int.random(in: 1...sides) }
        let sum = rolls.reduce(0, +)
        return computedOutput([("mode", .s("dice")), ("sides", .n(Double(sides))), ("count", .n(Double(count))),
            ("rolls", .arr(rolls.map { UVal.n(Double($0)) })), ("sum", .n(Double(sum))),
            ("average", .n(uRound(Double(sum) / Double(count), 4)))])
    }

    add("random-color") { input in
        let count = clampInt(uNum(input, "count", 5), 1, 100)
        struct Color { var hex: String; var rgb: String; var hsl: String }
        let colors: [Color] = (0..<count).map { _ in
            let r = Int.random(in: 0...255); let g = Int.random(in: 0...255); let b = Int.random(in: 0...255)
            let hex = String(format: "#%02X%02X%02X", r, g, b)
            let maxV = Double(max(r, g, b)) / 255; let minV = Double(min(r, g, b)) / 255
            let lightness = (maxV + minV) / 2
            var hue = 0.0; let delta = maxV - minV
            if delta != 0 {
                if maxV == Double(r) / 255 { hue = (Double(g - b) / 255 / delta).truncatingRemainder(dividingBy: 6) }
                else if maxV == Double(g) / 255 { hue = Double(b - r) / 255 / delta + 2 }
                else { hue = Double(r - g) / 255 / delta + 4 }
                hue *= 60
                if hue < 0 { hue += 360 }
            }
            let saturation = delta == 0 ? 0 : delta / (1 - abs(2 * lightness - 1))
            return Color(hex: hex, rgb: "rgb(\(r), \(g), \(b))",
                         hsl: "hsl(\(Int(jsRoundHalfUp(hue))), \(Int(jsRoundHalfUp(saturation * 100)))%, \(Int(jsRoundHalfUp(lightness * 100)))%)")
        }
        let html = "<div style=\"display:flex;gap:8px;flex-wrap:wrap\">" + colors.map { "<div style=\"width:72px;height:72px;border-radius:8px;background:\($0.hex)\" title=\"\($0.hex)\"></div>" }.joined() + "</div>"
        let arr = colors.map { UVal.json("{\"hex\":\(uJSONString($0.hex)),\"rgb\":\(uJSONString($0.rgb)),\"hsl\":\(uJSONString($0.hsl))}") }
        return computedOutput([("count", .n(Double(count))), ("colors", .arr(arr)), ("html", .s(html))])
    }

    add("random-name") { input in
        let first = ["Ada", "Linus", "Grace", "Alan", "Katherine", "Barbara", "Dennis", "Radia", "Tim", "Margaret", "Ken", "Frances", "Guido", "Anita", "James", "Jean", "Donald", "Edith"]
        let last = ["Lovelace", "Torvalds", "Hopper", "Turing", "Johnson", "Liskov", "Ritchie", "Perlman", "Berners-Lee", "Hamilton", "Thompson", "Allen", "Rossum", "Borg", "Gosling", "Bartik", "Knuth", "Clarke"]
        let count = clampInt(uNum(input, "count", 5), 1, 100)
        let names: [UVal] = (0..<count).map { _ in
            let f = first.randomElement()!; let l = last.randomElement()!
            let username = "\(f.lowercased()).\(l.lowercased())\(Int.random(in: 0...99))"
            return UVal.json("{\"first\":\(uJSONString(f)),\"last\":\(uJSONString(l)),\"full\":\(uJSONString("\(f) \(l)")),\"username\":\(uJSONString(username))}")
        }
        return computedOutput([("count", .n(Double(count))), ("names", .arr(names))])
    }

    add("random-picker") { input in
        var entries = uList(input, "entries")
        if entries.isEmpty {
            entries = (input.text ?? "").components(separatedBy: CharacterSet(charactersIn: "\n\r"))
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        if entries.isEmpty { throw invalid("random-picker", "Enter one entry per line.") }
        let count = max(1, min(entries.count, Int(jsRoundHalfUp(uNum(input, "count", 1)))))
        var shuffled = entries
        shuffled.shuffle()
        var rows: [(String, UVal)] = [("total", .n(Double(entries.count))), ("picked", .arr(shuffled.prefix(count).map(UVal.s)))]
        if uBool(input, "shuffleAll") { rows.append(("shuffled", .arr(shuffled.map(UVal.s)))) }
        rows.append(("seedless", .b(true)))
        return computedOutput(rows)
    }

    let selfBody: @Sendable (ToolInput) throws -> ToolOutput = { input in
        let minV = uNum(input, "min", 1); let maxV = uNum(input, "max", 100)
        let count = clampInt(uNum(input, "count", 1), 1, 1000)
        let unique = uBool(input, "unique")
        let sorted = uBool(input, "sorted")
        let integer = uHas(input, "integer") ? uBool(input, "integer", true) : true
        let span = maxV - minV
        var values: [Double] = []
        var seen = Set<Double>()
        var attempts = 0
        while values.count < count {
            attempts += 1
            if attempts > 100_000 { break } // web loop can spin forever when count exceeds distinct integers
            let value = minV + Double.random(in: 0..<1) * span
            let rounded = integer ? jsRoundHalfUp(value) : value
            if unique && seen.contains(rounded) && seen.count <= Int(floor(span)) + 1 { continue }
            seen.insert(rounded)
            values.append(rounded)
            if !unique && seen.count > 1_000_000 { break }
        }
        if sorted { values.sort() }
        return computedOutput([("min", .n(minV)), ("max", .n(maxV)), ("count", .n(Double(count))),
            ("unique", .b(unique)), ("sorted", .b(sorted)), ("values", .arr(values.map(UVal.n))),
            ("entropyBits", .n(uRound(Double(count) * log2(max(2, span)), 2)))])
    }

    engines["random-number"] = USlugEngine(slug: "random-number") { input, _ in
        let mode = uStr(input, "mode", "")
        if ["random-color", "random-name", "random-picker", "dice-roller"].contains(mode), let target = engines[mode] {
            return try await target.run(input)
        }
        return try selfBody(input)
    }
    return engines
}

func unitEngines() -> [String: any ToolEngine] {
    var engines: [String: any ToolEngine] = [:]
    func add(_ slug: String, _ body: @escaping @Sendable (ToolInput) throws -> ToolOutput) {
        engines[slug] = slugEngine(slug, body)
    }
    let length: [String: Double] = ["mm": 0.001, "cm": 0.01, "m": 1, "km": 1000, "in": 0.0254, "ft": 0.3048, "yd": 0.9144, "mi": 1609.344, "nmi": 1852, "micron": 1e-6, "nm": 1e-9, "angstrom": 1e-10, "fathom": 1.8288, "furlong": 201.168, "mil": 2.54e-5]
    let weight: [String: Double] = ["mg": 1e-6, "g": 0.001, "kg": 1, "t": 1000, "tonne": 1000, "ug": 1e-9, "ct": 0.0002, "oz": 0.028349523125, "lb": 0.45359237, "st": 6.35029318, "us_ton": 907.18474, "uk_ton": 1016.0469088, "grain": 6.479891e-5]
    let speed: [String: Double] = ["m/s": 1, "km/h": 1.0 / 3.6, "mph": 0.44704, "knot": 0.5144444444444445, "ft/s": 0.3048, "mach": 343]
    let area: [String: Double] = ["mm²": 1e-6, "cm²": 1e-4, "m²": 1, "km²": 1e6, "in²": 0.00064516, "ft²": 0.09290304, "yd²": 0.83612736, "acre": 4046.8564224, "hectare": 10000, "mi²": 2589988.110336]
    let volume: [String: Double] = ["ml": 1e-6, "l": 0.001, "m³": 1, "cm³": 1e-6, "mm³": 1e-9, "tsp": 4.92892159375e-6, "tbsp": 1.478676478125e-5, "floz": 2.95735295625e-5, "cup": 0.0002365882365, "pint": 0.000473176473, "quart": 0.000946352946, "gallon": 0.003785411784, "in³": 1.6387064e-5, "ft³": 0.028316846592]
    let bytesMap: [String: Double] = ["b": 1, "B": 1, "byte": 1, "kb": 1000, "kB": 1000, "mb": 1e6, "MB": 1e6, "gb": 1e9, "GB": 1e9, "tb": 1e12, "TB": 1e12, "pb": 1e15, "PB": 1e15, "kib": 1024, "KiB": 1024, "mib": 1048576, "MiB": 1048576, "gib": 1073741824, "GiB": 1073741824, "tib": 1099511627776, "TiB": 1099511627776, "bit": 0.125]

    func converter(_ slug: String, _ table: [String: Double], _ defaultFrom: String, _ defaultTo: String) {
        add(slug) { input in
            let value = uNum(input, "value", 1)
            let from = uStr(input, "from", defaultFrom); let to = uStr(input, "to", defaultTo)
            return computedOutput([("value", .n(value)), ("from", .s(from)), ("to", .s(to)),
                ("result", .n(uRound(try convertFactor(value, from, to, table, slug: slug), 10)))])
        }
    }
    converter("length-converter", length, "m", "ft")
    converter("weight-converter", weight, "kg", "lb")
    converter("speed-converter", speed, "km/h", "mph")
    converter("area-converter", area, "m²", "ft²")
    converter("volume-converter", volume, "l", "gallon")
    converter("bytes-converter", bytesMap, "MB", "MiB")
    add("temperature-converter") { input in
        let value = uNum(input, "value", 0)
        let from = uStr(input, "from", "c"); let to = uStr(input, "to", "f")
        return computedOutput([("value", .n(value)), ("from", .s(from)), ("to", .s(to)),
            ("result", .n(uRound(try convertTemperature(value, from, to, slug: "temperature-converter"), 10)))])
    }

    // unit-converter.ts has its own (smaller, approximate) TABLES; preset slugs use helpers/units tables above.
    let tables: [String: [String: Double]] = [
        "length": ["mm": 0.001, "cm": 0.01, "m": 1, "km": 1000, "in": 0.0254, "ft": 0.3048, "yd": 0.9144, "mi": 1609.344],
        "weight": ["mg": 1e-6, "g": 0.001, "kg": 1, "oz": 0.028349523125, "lb": 0.45359237, "st": 6.35029318],
        "speed": ["m/s": 1, "km/h": 0.2777777778, "mph": 0.44704, "knot": 0.5144444444444445],
        "area": ["m²": 1, "km²": 1e6, "ft²": 0.09290304, "acre": 4046.8564224, "hectare": 10000],
        "volume": ["ml": 1e-6, "l": 0.001, "gallon": 0.003785411784, "cup": 0.0002365882365],
        "data": ["B": 1, "KB": 1000, "MB": 1e6, "GB": 1e9, "KiB": 1024, "MiB": 1048576, "GiB": 1073741824],
    ]
    engines["unit-converter"] = USlugEngine(slug: "unit-converter") { input, _ in
        let kind = uStr(input, "kind", "")
        if !kind.isEmpty, let target = engines[kind] { return try await target.run(input) }
        let dimension = uStr(input, "dimension", "length")
        let table = tables[dimension] ?? tables["length"]!
        let value = uNum(input, "value", 1)
        let keys = Array(table.keys)
        // Object.keys order in web is insertion order; rebuild from literal order via known lists.
        let ordered = ["length": ["mm", "cm", "m", "km", "in", "ft", "yd", "mi"],
                       "weight": ["mg", "g", "kg", "oz", "lb", "st"],
                       "speed": ["m/s", "km/h", "mph", "knot"],
                       "area": ["m²", "km²", "ft²", "acre", "hectare"],
                       "volume": ["ml", "l", "gallon", "cup"],
                       "data": ["B", "KB", "MB", "GB", "KiB", "MiB", "GiB"]][dimension] ?? ["mm", "cm", "m", "km", "in", "ft", "yd", "mi"]
        _ = keys
        let from = uHas(input, "from") ? uStr(input, "from", "") : (ordered.first ?? "")
        let to = uHas(input, "to") ? uStr(input, "to", "") : (ordered.count > 1 ? ordered[1] : from)
        guard table[from] != nil, table[to] != nil else { throw invalid("unit-converter", "Choose supported \(dimension) units.") }
        return computedOutput([("value", .n(value)), ("from", .s(from)), ("to", .s(to)), ("dimension", .s(dimension)),
            ("result", .n(uRound(value * table[from]! / table[to]!, 10)))])
    }
    return engines
}
