import Foundation

// MARK: - Case conversion (web `wordsOf` / `toCase`)

/// Splits on `[^A-Za-z0-9]+` runs, then on camel boundaries:
/// lower/digit -> Upper, and Upper run -> UpperLower (`XMLHttp` -> `XML`, `Http`).
func dcWordsOf(_ value: String) -> [String] {
    func isAlnum(_ c: Character) -> Bool {
        guard let v = c.asciiValue else { return false }
        return (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
    }
    func isUpper(_ c: Character) -> Bool {
        guard let v = c.asciiValue else { return false }
        return v >= 65 && v <= 90
    }
    func isLower(_ c: Character) -> Bool {
        guard let v = c.asciiValue else { return false }
        return v >= 97 && v <= 122
    }
    func isDigit(_ c: Character) -> Bool {
        guard let v = c.asciiValue else { return false }
        return v >= 48 && v <= 57
    }
    var words: [String] = []
    var token = ""
    func flush(_ tok: String) {
        guard !tok.isEmpty else { return }
        let chars = Array(tok)
        var start = 0
        for i in 1..<chars.count {
            let lowerToUpper = (isLower(chars[i - 1]) || isDigit(chars[i - 1])) && isUpper(chars[i])
            let acronymEnd = isUpper(chars[i - 1]) && isUpper(chars[i])
                && i + 1 < chars.count && isLower(chars[i + 1])
            if lowerToUpper || acronymEnd {
                words.append(String(chars[start..<i]))
                start = i
            }
        }
        words.append(String(chars[start...]))
    }
    for c in value {
        if isAlnum(c) { token.append(c) } else { flush(token); token = "" }
    }
    flush(token)
    return words
}

func dcToCase(_ value: String, style: String, separator: String = "-") -> String {
    let words = dcWordsOf(value).map { $0.lowercased() }
    if words.isEmpty { return "" }
    func cap(_ w: String) -> String {
        w.isEmpty ? w : w.prefix(1).uppercased() + String(w.dropFirst())
    }
    switch style {
    case "camel": return words[0] + words.dropFirst().map(cap).joined()
    case "pascal": return words.map(cap).joined()
    case "snake": return words.joined(separator: "_")
    case "kebab": return words.joined(separator: "-")
    case "constant": return words.joined(separator: "_").uppercased()
    case "dot": return words.joined(separator: ".")
    case "path": return words.joined(separator: "/")
    case "lower": return value.lowercased()
    case "upper": return value.uppercased()
    case "title": return words.map(cap).joined(separator: " ")
    case "sentence":
        let s = words.joined(separator: " ")
        return s.prefix(1).uppercased() + String(s.dropFirst())
    case "slug":
        let sep = separator.isEmpty ? "-" : separator
        let joined = words.joined(separator: sep)
        return joined.filter { c in
            c.isASCII && (c.isLetter || c.isNumber || "._~-".contains(c))
        }.lowercased()
    default: return ""
    }
}

func dcCase(_ input: ToolInput) async throws -> ToolOutput {
    let styleMap: [String: String] = [
        "camel-case": "camel", "pascal-case": "pascal", "snake-case": "snake",
        "kebab-case": "kebab", "constant-case": "constant", "dot-case": "dot",
        "path-case": "path", "lowercase": "lower", "uppercase": "upper",
        "title-case": "title", "sentence-case": "sentence", "slug-generator": "slug",
    ]
    let style = styleMap[input.slug] ?? "lower"
    let value = try dcRequiredText(input)
    let sep = dcOptStr(input, "separator", "-")
    return dcTextOutput(dcToCase(value, style: style, separator: sep))
}

// MARK: - Whitespace visualizer

func dcWhitespace(_ input: ToolInput) async throws -> ToolOutput {
    let text = try dcRequiredText(input)
    var visible = ""
    for scalar in text.unicodeScalars {
        switch scalar.value {
        case 0x20: visible += "·"
        case 0x09: visible += "→"
        case 0x00A0: visible += "⍽"
        case 0x0D: visible += "␍"
        case 0x0A: visible += "␊"
        case 0x200B, 0xFEFF: visible += "⌀"
        default: visible.unicodeScalars.append(scalar)
        }
    }
    let html = "<pre>\(dcEscapeHTML(visible))</pre>"
    return ToolOutput(text: visible, preview: PreviewPayload(kind: .html, html: html))
}

// MARK: - Git tables

let dcGitCommandsTable: [(String, String)] = [
    ("git status", "Show working tree and staged changes."),
    ("git add .", "Stage all changes in the current directory."),
    ("git commit -m \"message\"", "Commit staged changes with a message."),
    ("git switch -c feature/name", "Create and switch to a new branch."),
    ("git merge main", "Merge main into the current branch."),
    ("git rebase main", "Reapply current commits on top of main."),
    ("git log --oneline --graph", "Compact commit history with branch graph."),
    ("git restore --staged file", "Unstage a file without changing its contents."),
    ("git restore file", "Discard unstaged changes to a file."),
    ("git reset --soft HEAD~1", "Undo the last commit and keep changes staged."),
    ("git revert HEAD", "Create a new commit that undoes the last commit."),
    ("git stash", "Save uncommitted changes for later."),
    ("git cherry-pick <sha>", "Apply a commit from another branch."),
    ("git push -u origin <branch>", "Push a branch and set upstream tracking."),
    ("git remote -v", "List configured remotes."),
]

func dcGitCommands(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    let query = dcQueryOf(input).lowercased()
    let filtered = dcGitCommandsTable.filter {
        query.isEmpty || $0.0.contains(query) || $0.1.lowercased().contains(query)
    }
    let rows = filtered.isEmpty ? dcGitCommandsTable : filtered
    let text = rows.map { "\($0.0) — \($0.1)" }.joined(separator: "\n")
    return dcTextOutput(text, metadata: ["commands": .number(Double(rows.count))])
}

let dcGitignoreTemplates: [String: [String]] = [
    "Node": ["node_modules/", "dist/", ".env", "*.log", ".npm/"],
    "Python": ["__pycache__/", "*.py[cod]", ".venv/", "*.egg-info/", ".pytest_cache/"],
    "Go": ["bin/", "*.exe", "*.test", "vendor/", "coverage.out"],
    "Rust": ["target/", "Cargo.lock", "*.rs.bk"],
    "Next": [".next/", "out/", ".env*.local", "next-env.d.ts"],
    "IDE": [".idea/", ".vscode/", "*.swp", "*.iml"],
    "OS": [".DS_Store", "Thumbs.db", "desktop.ini"],
]

func dcGitignore(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    var selected = input.options.list("templates")
    if selected.isEmpty {
        selected = dcOptStr(input, "templates", "Node,OS")
            .split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var lines: [String] = []
    for name in selected {
        guard let tpl = dcGitignoreTemplates[name] else {
            throw dcInvalid(input.slug, "Unknown gitignore template \"\(name)\".")
        }
        lines.append("# \(name)")
        lines.append(contentsOf: tpl)
        lines.append("")
    }
    let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    return dcTextOutput(text)
}

func dcConventionalCommit(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    let type = dcOptStr(input, "type", "feat")
    if type.isEmpty || !type.allSatisfy({ $0 >= "a" && $0 <= "z" }) {
        throw dcInvalid(input.slug, "Commit type must be lowercase letters only.")
    }
    let scope = dcOptStr(input, "scope", "")
    let breaking = dcOptBool(input, "breaking", false)
    let description: String
    if input.options.values["description"] != nil {
        description = dcOptStr(input, "description", "")
    } else {
        description = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if description.isEmpty {
        throw dcInvalid(input.slug, "A commit description is required.")
    }
    let body = dcOptStr(input, "body", "")
    let footer = dcOptStr(input, "footer", "")
    let header = "\(type)\(scope.isEmpty ? "" : "(\(scope))")\(breaking ? "!" : ""): \(description)"
    var text = header
    if !body.isEmpty { text += "\n\n\(body)" }
    if !footer.isEmpty { text += "\n\n\(footer)" }
    return dcTextOutput(text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n")
}

func dcGitBranch(_ input: ToolInput) async throws -> ToolOutput {
    let description = try dcRequiredText(input)
    // Web applies NFKD, keeps [a-z0-9\s-], collapses runs, trims one leading
    // and trailing hyphen, then slices to 60 chars.
    let decomposed = (description as NSString).decomposedStringWithCompatibilityMapping
    var kept = ""
    for c in decomposed.lowercased() {
        if (c >= "a" && c <= "z") || (c >= "0" && c <= "9") || c == "-" || c.isWhitespace {
            kept.append(c)
        }
    }
    var slug = dcRegexReplace("[\\s-]+", "-", in: kept) ?? kept
    if slug.hasPrefix("-") { slug.removeFirst() }
    if slug.hasSuffix("-") { slug.removeLast() }
    slug = String(slug.prefix(60))
    if slug.isEmpty {
        throw dcInvalid(input.slug, "Branch name is empty after normalization.")
    }
    let prefix = dcOptStr(input, "prefix", "feature")
    let ticket = dcOptStr(input, "ticket", "").lowercased()
        .filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") }
    let name = [prefix, ticket, slug].filter { !$0.isEmpty }.joined(separator: "/")
    return dcTextOutput(name)
}

// MARK: - SemVer

struct DcSemVer {
    var major: Int, minor: Int, patch: Int
    var pre: [String] = [], build: [String] = []
}

func dcParseSemVer(_ slug: String, _ value: String) throws -> DcSemVer {
    var s = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("v") { s.removeFirst() }
    // ^(\d+)\.(\d+)\.(\d+)(?:-([\w.-]+))?(?:\+([\w.-]+))?$
    func isDigit(_ c: Character) -> Bool { c >= "0" && c <= "9" }
    func isWord(_ c: Character) -> Bool {
        (c >= "0" && c <= "9") || (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || c == "_" || c == "." || c == "-"
    }
    let chars = Array(s)
    var i = 0
    func digits() -> String? {
        let start = i
        while i < chars.count && isDigit(chars[i]) { i += 1 }
        return i > start ? String(chars[start..<i]) : nil
    }
    guard let maj = digits(), i < chars.count, chars[i] == "." else {
        throw dcInvalid(slug, "Invalid semantic version \"\(value)\".")
    }
    i += 1
    guard let min = digits(), i < chars.count, chars[i] == "." else {
        throw dcInvalid(slug, "Invalid semantic version \"\(value)\".")
    }
    i += 1
    guard let pat = digits(), let major = Int(maj), let minor = Int(min), let patch = Int(pat) else {
        throw dcInvalid(slug, "Invalid semantic version \"\(value)\".")
    }
    var v = DcSemVer(major: major, minor: minor, patch: patch)
    if i < chars.count && chars[i] == "-" {
        i += 1
        let start = i
        while i < chars.count && isWord(chars[i]) { i += 1 }
        guard i > start else { throw dcInvalid(slug, "Invalid semantic version \"\(value)\".") }
        v.pre = String(chars[start..<i]).split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    }
    if i < chars.count && chars[i] == "+" {
        i += 1
        let start = i
        while i < chars.count && isWord(chars[i]) { i += 1 }
        guard i > start else { throw dcInvalid(slug, "Invalid semantic version \"\(value)\".") }
        v.build = String(chars[start..<i]).split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    }
    guard i == chars.count else {
        throw dcInvalid(slug, "Invalid semantic version \"\(value)\".")
    }
    return v
}

func dcSemVerString(_ v: DcSemVer) -> String {
    "\(v.major).\(v.minor).\(v.patch)"
        + (v.pre.isEmpty ? "" : "-\(v.pre.joined(separator: "."))")
        + (v.build.isEmpty ? "" : "+\(v.build.joined(separator: "."))")
}

func dcCompareSemVer(_ a: DcSemVer, _ b: DcSemVer) -> Int {
    if a.major != b.major { return a.major - b.major }
    if a.minor != b.minor { return a.minor - b.minor }
    if a.patch != b.patch { return a.patch - b.patch }
    if a.pre.count != b.pre.count { return a.pre.isEmpty ? 1 : -1 }
    for idx in a.pre.indices {
        let av = a.pre[idx], bv = b.pre[idx]
        let an = av.isEmpty ? 0.0 : Double(av)
        let bn = bv.isEmpty ? 0.0 : Double(bv)
        if let an, let bn, an != bn { return an < bn ? -1 : 1 }
        if av != bv { return av < bv ? -1 : 1 }
    }
    return 0
}

func dcBumpSemVer(_ slug: String, _ v: DcSemVer, _ part: String) throws -> DcSemVer {
    var next = v
    next.pre = []
    next.build = []
    switch part {
    case "major": next.major += 1; next.minor = 0; next.patch = 0
    case "minor": next.minor += 1; next.patch = 0
    case "patch": next.patch += 1
    default:
        throw dcInvalid(slug, "Unknown bump part \"\(part)\". Use major, minor or patch.")
    }
    return next
}

func dcSatisfiesRange(_ slug: String, _ version: DcSemVer, _ range: String) throws -> Bool {
    let clean = range.trimmingCharacters(in: .whitespaces)
    if clean == "*" || clean.isEmpty { return true }
    if clean.hasPrefix("^") {
        let min = try dcParseSemVer(slug, String(clean.dropFirst()))
        return dcCompareSemVer(version, min) >= 0 && version.major == min.major
    }
    if clean.hasPrefix("~") {
        let min = try dcParseSemVer(slug, String(clean.dropFirst()))
        return dcCompareSemVer(version, min) >= 0 && version.major == min.major && version.minor == min.minor
    }
    var op = ""
    var rest = clean
    for cand in [">=", "<=", ">", "<", "="] where clean.hasPrefix(cand) {
        op = cand
        rest = String(clean.dropFirst(cand.count))
        break
    }
    rest = rest.trimmingCharacters(in: .whitespaces)
    guard !rest.isEmpty else {
        throw dcInvalid(slug, "Unsupported semver range \"\(range)\".")
    }
    let target = try dcParseSemVer(slug, rest)
    let cmp = dcCompareSemVer(version, target)
    switch op {
    case ">=": return cmp >= 0
    case "<=": return cmp <= 0
    case ">": return cmp > 0
    case "<": return cmp < 0
    default: return cmp == 0
    }
}

func dcSemverParse(_ input: ToolInput) async throws -> ToolOutput {
    let v = try dcParseSemVer(input.slug, try dcRequiredText(input))
    let text = "Major: \(v.major)\nMinor: \(v.minor)\nPatch: \(v.patch)\n"
        + "Pre-release: \(v.pre.isEmpty ? "none" : v.pre.joined(separator: "."))\n"
        + "Build: \(v.build.isEmpty ? "none" : v.build.joined(separator: "."))"
    return dcTextOutput(text, metadata: [
        "major": .number(Double(v.major)), "minor": .number(Double(v.minor)),
        "patch": .number(Double(v.patch)),
    ])
}

func dcSemverCalc(_ input: ToolInput) async throws -> ToolOutput {
    let v = try dcParseSemVer(input.slug, try dcRequiredText(input))
    let bump = dcOptStr(input, "bump", "none")
    let compare = dcOptStr(input, "compare", "")
    let range = dcOptStr(input, "range", "")
    var lines = ["version: \(dcSemVerString(v))"]
    var meta: [String: MetadataValue] = ["version": .string(dcSemVerString(v))]
    if bump != "none" {
        let bumped = dcSemVerString(try dcBumpSemVer(input.slug, v, bump))
        lines.append("bumped: \(bumped)")
        meta["bumped"] = .string(bumped)
    }
    if !compare.isEmpty {
        let cmp = dcCompareSemVer(v, try dcParseSemVer(input.slug, compare))
        lines.append("comparison: \(cmp)")
        meta["comparison"] = .number(Double(cmp))
    }
    if !range.isEmpty {
        let sat = try dcSatisfiesRange(input.slug, v, range)
        lines.append("satisfies: \(sat)")
        meta["satisfies"] = .bool(sat)
    }
    return dcTextOutput(lines.joined(separator: "\n"), metadata: meta)
}

// MARK: - GitHub URL parser

func dcGithubURL(_ input: ToolInput) async throws -> ToolOutput {
    let raw = try dcRequiredText(input)
    guard let comps = URLComponents(string: raw), let scheme = comps.scheme,
          ["http", "https"].contains(scheme.lowercased()) else {
        throw dcInvalid(input.slug, "Invalid URL: cannot parse \"\(raw)\".")
    }
    let parts = comps.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    guard parts.count >= 2 else {
        throw dcInvalid(input.slug, "GitHub URL must contain an owner and repository.")
    }
    let owner = parts[0]
    var repo = parts[1]
    if repo.hasSuffix(".git") { repo = String(repo.dropLast(4)) }
    var ref = "main"
    var path = parts.dropFirst(2).joined(separator: "/")
    if parts.count >= 3 && (parts[2] == "tree" || parts[2] == "blob") {
        ref = parts.count >= 4 ? parts[3] : "main"
        path = parts.dropFirst(4).joined(separator: "/")
    }
    let base = "https://github.com/\(owner)/\(repo)"
    let data: [(String, String)] = [
        ("owner", owner), ("repo", repo), ("ref", ref), ("path", path),
        ("clone", "\(base).git"),
        ("zip", "\(base)/archive/refs/heads/\(ref).zip"),
        ("raw", path.isEmpty ? "" : "https://raw.githubusercontent.com/\(owner)/\(repo)/\(ref)/\(path)"),
    ]
    let text = data.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
    return dcTextOutput(text, metadata: ["owner": .string(owner), "repo": .string(repo)])
}

// MARK: - Mock JSON

func dcMockJSON(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    let count = Swift.max(1, Swift.min(1000, Int(dcRound(dcOptNum(input, "count", 10)))))
    let kind = dcOptStr(input, "kind", "users")
    let fields = kind == "orders"
        ? ["id", "userId", "total", "status", "created"]
        : ["id", "name", "email", "age", "city", "active"]
    var state = UInt32(bitPattern: Int32(dcOptNum(input, "seed", 42)))
    func rand() -> Double {
        state = state &* 1664525 &+ 1013904223
        return Double(state) / 4294967296.0
    }
    func valueFor(_ field: String, _ i: Int) -> Any {
        let f = field.lowercased()
        if f.hasSuffix("id") { return i + 1 }
        if f.contains("name") { return ["Avery", "Blair", "Casey", "Devon", "Elliot", "Finley"][Int(rand() * 6)] }
        if f.contains("email") { return "user\(i + 1)@example.com" }
        if f.contains("age") { return 18 + Int(rand() * 60) }
        if f.contains("price") || f.contains("amount") || f.contains("total") {
            return dcRound(rand() * 100000) / 100
        }
        if f.contains("date") || f.contains("created") || f.contains("updated") {
            let days = Int(rand() * 700)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(secondsFromGMT: 0)!
            let date = cal.date(byAdding: .day, value: 1 + days,
                                to: Date(timeIntervalSince1970: 1704067200))!
            let fmt = DateFormatter()
            fmt.calendar = cal
            fmt.timeZone = TimeZone(secondsFromGMT: 0)
            fmt.dateFormat = "yyyy-MM-dd"
            fmt.locale = Locale(identifier: "en_US_POSIX")
            return fmt.string(from: date)
        }
        if f.contains("active") || f.contains("enabled") || f.contains("paid") { return rand() > 0.5 }
        if f.contains("city") { return ["London", "Paris", "Tokyo", "Delhi", "Toronto"][Int(rand() * 5)] }
        if f.contains("status") { return ["pending", "active", "shipped", "cancelled"][Int(rand() * 4)] }
        return "value-\(i + 1)"
    }
    func jsonFragment(_ v: Any) -> String {
        switch v {
        case let b as Bool: return b ? "true" : "false"
        case let n as Int: return String(n)
        case let d as Double: return dcJSNum(d)
        default: return dcJSONString(String(describing: v))
        }
    }
    let indent = Int(dcRound(dcOptNum(input, "indent", 2)))
    var recordsJSON: [String] = []
    for i in 0..<count {
        let parts = fields.map { f in
            let key = dcJSONString(f)
            let value = jsonFragment(valueFor(f, i))
            return indent > 0 ? "    \(key): \(value)" : "\(key):\(value)"
        }
        if indent > 0 {
            recordsJSON.append("  {\n" + parts.joined(separator: ",\n") + "\n  }")
        } else {
            recordsJSON.append("{" + parts.joined(separator: ",") + "}")
        }
    }
    let text = indent > 0
        ? "[\n" + recordsJSON.joined(separator: ",\n") + "\n]"
        : "[" + recordsJSON.joined(separator: ",") + "]"
    return dcTextOutput(text, metadata: ["records": .number(Double(count))])
}

// MARK: - SQL helpers (in-clause, insert generator)

func dcJSStringOfJSON(_ v: Any) -> String {
    switch v {
    case is NSNull: return "null"
    case let b as Bool: return b ? "true" : "false"
    case let n as NSNumber:
        if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
        return dcJSNum(n.doubleValue)
    case let s as String: return s
    default: return "[object Object]"
    }
}

enum DcJSONValue {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([DcJSONValue])
    case object([(String, DcJSONValue)])
}

func dcParseJSONValue(_ text: String) throws -> DcJSONValue {
    let chars = Array(text)
    var pos = 0
    func skipWS() {
        while pos < chars.count && (chars[pos] == " " || chars[pos] == "\t" || chars[pos] == "\n" || chars[pos] == "\r") { pos += 1 }
    }
    func parseString() throws -> String {
        guard pos < chars.count && chars[pos] == "\"" else { throw dcInvalid("json", "Invalid JSON.") }
        pos += 1
        var out = ""
        while pos < chars.count {
            let c = chars[pos]
            if c == "\"" { pos += 1; return out }
            if c == "\\" {
                guard pos + 1 < chars.count else { break }
                let e = chars[pos + 1]
                switch e {
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "/": out.append("/")
                case "b": out.append("\u{8}")
                case "f": out.append("\u{C}")
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "u":
                    guard pos + 5 < chars.count,
                          let v = UInt32(String(chars[(pos + 2)...(pos + 5)]), radix: 16),
                          let scalar = UnicodeScalar(v) else {
                        throw dcInvalid("json", "Invalid JSON string escape.")
                    }
                    out.unicodeScalars.append(scalar)
                    pos += 4
                default:
                    throw dcInvalid("json", "Invalid JSON string escape.")
                }
                pos += 2
                continue
            }
            out.append(c)
            pos += 1
        }
        throw dcInvalid("json", "Unterminated JSON string.")
    }
    func parseValue() throws -> DcJSONValue {
        skipWS()
        guard pos < chars.count else { throw dcInvalid("json", "Unexpected end of JSON.") }
        let c = chars[pos]
        if c == "{" {
            pos += 1
            var pairs: [(String, DcJSONValue)] = []
            skipWS()
            if pos < chars.count && chars[pos] == "}" { pos += 1; return .object(pairs) }
            while true {
                skipWS()
                let key = try parseString()
                skipWS()
                guard pos < chars.count && chars[pos] == ":" else { throw dcInvalid("json", "Expected ':' in JSON object.") }
                pos += 1
                let value = try parseValue()
                pairs.append((key, value))
                skipWS()
                guard pos < chars.count else { throw dcInvalid("json", "Unterminated JSON object.") }
                if chars[pos] == "," { pos += 1; continue }
                if chars[pos] == "}" { pos += 1; break }
                throw dcInvalid("json", "Expected ',' or '}' in JSON object.")
            }
            return .object(pairs)
        }
        if c == "[" {
            pos += 1
            var items: [DcJSONValue] = []
            skipWS()
            if pos < chars.count && chars[pos] == "]" { pos += 1; return .array(items) }
            while true {
                items.append(try parseValue())
                skipWS()
                guard pos < chars.count else { throw dcInvalid("json", "Unterminated JSON array.") }
                if chars[pos] == "," { pos += 1; continue }
                if chars[pos] == "]" { pos += 1; break }
                throw dcInvalid("json", "Expected ',' or ']' in JSON array.")
            }
            return .array(items)
        }
        if c == "\"" { return .string(try parseString()) }
        let rest = String(chars[pos...])
        if rest.hasPrefix("true") { pos += 4; return .bool(true) }
        if rest.hasPrefix("false") { pos += 5; return .bool(false) }
        if rest.hasPrefix("null") { pos += 4; return .null }
        var num = ""
        while pos < chars.count && "+-0123456789.eE".contains(chars[pos]) {
            num.append(chars[pos])
            pos += 1
        }
        guard Double(num) != nil else { throw dcInvalid("json", "Invalid JSON value.") }
        return .number(num)
    }
    let value = try parseValue()
    skipWS()
    guard pos >= chars.count else { throw dcInvalid("json", "Trailing characters after JSON value.") }
    return value
}

func dcJSStringOfValue(_ v: DcJSONValue) -> String {
    switch v {
    case .null: return "null"
    case .bool(let b): return b ? "true" : "false"
    case .number(let raw):
        if let d = Double(raw) { return dcJSNum(d) }
        return raw
    case .string(let s): return s
    case .array, .object: return "[object Object]"
    }
}

func dcSQLInClause(_ input: ToolInput) async throws -> ToolOutput {
    let raw = try dcRequiredText(input)
    var values: [String] = []
    let trimmed = raw.drop(while: { $0.isWhitespace })
    if trimmed.hasPrefix("[") {
        let parsed: DcJSONValue
        do {
            parsed = try dcParseJSONValue(raw)
        } catch {
            throw dcInvalid(input.slug, "Invalid JSON: cannot parse array.")
        }
        guard case .array(let arr) = parsed else {
            throw dcInvalid(input.slug, "Invalid JSON: cannot parse array.")
        }
        values = arr.map(dcJSStringOfValue)
    } else {
        values = raw.split { $0 == "\n" || $0 == "," }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    if values.isEmpty {
        throw dcInvalid(input.slug, "No values supplied for the IN clause.")
    }
    let text = "IN (" + values.map { "'" + $0.replacingOccurrences(of: "'", with: "''") + "'" }
        .joined(separator: ", ") + ")"
    return dcTextOutput(text, metadata: ["values": .number(Double(values.count))])
}

func dcSQLIdentifier(_ name: String, _ dialect: String) -> String {
    let clean = String(name.map { c -> Character in
        (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || (c >= "0" && c <= "9") || c == "_" ? c : "_"
    })
    if dialect == "mysql" { return "`\(clean)`" }
    if dialect == "mssql" { return "[\(clean)]" }
    return "\"\(clean)\""
}

func dcSQLLiteral(_ value: String) -> String {
    if value.isEmpty { return "NULL" }
    return "'" + value.replacingOccurrences(of: "'", with: "''") + "'"
}

/// Minimal CSV parse for the insert generator: quoted fields, doubled quotes.
func dcParseCSVSimple(_ text: String) -> (headers: [String], rows: [[String: String]]) {
    var grid: [[String]] = []
    var row: [String] = []
    var field = ""
    var inQuotes = false
    let chars = Array(text)
    var i = 0
    func endField() { row.append(field); field = "" }
    func endRow() {
        endField()
        grid.append(row)
        row = []
    }
    while i < chars.count {
        let c = chars[i]
        if inQuotes {
            if c == "\"" {
                if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 2; continue }
                inQuotes = false
            } else { field.append(c) }
        } else if c == "\"" && field.isEmpty {
            inQuotes = true
        } else if c == "," {
            endField()
        } else if c == "\n" {
            endRow()
        } else if c == "\r" {
            if i + 1 < chars.count && chars[i + 1] == "\n" { i += 1; endRow() } else { endRow() }
        } else {
            field.append(c)
        }
        i += 1
    }
    if !field.isEmpty || !row.isEmpty { endRow() }
    grid = grid.filter { !($0.count == 1 && $0[0].isEmpty) }
    guard let headers = grid.first else { return ([], []) }
    let rows = grid.dropFirst().map { line in
        var dict: [String: String] = [:]
        for (idx, h) in headers.enumerated() {
            dict[h] = idx < line.count ? line[idx] : ""
        }
        return dict
    }
    return (headers, rows)
}

func dcSQLInsert(_ input: ToolInput) async throws -> ToolOutput {
    let raw = try dcRequiredText(input)
    let dialect = dcOptStr(input, "dialect", "postgres")
    let table = dcOptStr(input, "table", "data")
    var headers: [String] = []
    var rows: [[String: String]] = []
    let trimmed = raw.drop(while: { $0.isWhitespace })
    if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
        let parsed: DcJSONValue
        do {
            parsed = try dcParseJSONValue(raw)
        } catch {
            throw dcInvalid(input.slug, "Invalid JSON: cannot parse input.")
        }
        let array: [DcJSONValue]
        switch parsed {
        case .array(let items): array = items
        default: array = [parsed]
        }
        var objects: [[(String, DcJSONValue)]] = []
        for item in array {
            guard case .object(let pairs) = item else {
                throw dcInvalid(input.slug, "Expected an array of objects.")
            }
            objects.append(pairs)
        }
        guard !objects.isEmpty else {
            throw dcInvalid(input.slug, "Expected an array of objects.")
        }
        var flat: [[String: String]] = []
        var seen: [String] = []
        for pairs in objects {
            var row: [String: String] = [:]
            for (k, v) in pairs {
                if case .null = v { row[k] = "" } else { row[k] = dcJSStringOfValue(v) }
                if !seen.contains(k) { seen.append(k) }
            }
            flat.append(row)
        }
        headers = seen
        rows = flat.map { row in
            var out: [String: String] = [:]
            for h in headers { out[h] = row[h] ?? "" }
            return out
        }
    } else {
        let parsed = dcParseCSVSimple(raw)
        headers = parsed.headers
        rows = parsed.rows
    }
    guard !headers.isEmpty else {
        throw dcInvalid(input.slug, "At least one column is required for SQL output.")
    }
    let t = dcSQLIdentifier(table, dialect)
    let cols = headers.map { dcSQLIdentifier($0, dialect) }.joined(separator: ", ")
    let text = rows.map { row in
        "INSERT INTO \(t) (\(cols)) VALUES ("
            + headers.map { dcSQLLiteral(row[$0] ?? "") }.joined(separator: ", ") + ");"
    }.joined(separator: "\n")
    return dcTextOutput(text, metadata: ["statements": .number(Double(rows.count))], kind: .code)
}
