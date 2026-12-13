import Foundation

public enum RuntimeHttpPackage {
    public static func engines() -> [String: any ToolEngine] {
        engines(transport: URLSessionRuntimeHttpTransport())
    }

    public static func engines(transport: any RuntimeHTTPTransport) -> [String: any ToolEngine] {
        let generator = RequestGeneratorEngine()
        return [
            "axios-generator": generator,
            "browser-info": BrowserInfoEngine(),
            "css-playground": PlaygroundEngine(language: "css"),
            "curl-converter": CurlConverterEngine(),
            "curl-generator": generator,
            "fetch-generator": generator,
            "html-playground": PlaygroundEngine(language: "html"),
            "http-client": HttpClientEngine(transport: transport),
            "httpie-generator": generator,
            "javascript-playground": PlaygroundEngine(language: "javascript"),
            "keyboard-tester": KeyboardTesterEngine(),
            "user-agent": UserAgentEngine(),
        ]
    }
}

// MARK: - Shared helpers

func rhSopt(_ input: ToolInput, _ key: String, _ fallback: String = "") -> String {
    if case .string(let s) = input.options.values[key] { return s }
    return fallback
}

func rhBopt(_ input: ToolInput, _ key: String, _ fallback: Bool) -> Bool {
    guard let v = input.options.values[key] else { return fallback }
    switch v {
    case .bool(let b): return b
    case .string(let s): return s == "true" || s == "1" || s == "yes"
    case .number(let n): return n != 0
    default: return fallback
    }
}

func rhCheckSize(_ text: String, slug: String) throws {
    if text.utf8.count > 10 * 1024 * 1024 {
        throw EngineError.tooLarge(slug: slug, message: "Input exceeds the 10 MiB limit.")
    }
}

func rhRequiredText(_ input: ToolInput, slug: String) throws -> String {
    if let t = input.text {
        try rhCheckSize(t, slug: slug)
        return t
    }
    if let f = input.files.first, let s = String(data: f.data, encoding: .utf8) {
        try rhCheckSize(s, slug: slug)
        return s
    }
    throw EngineError.invalidInput(slug: slug, message: "Text input is required.")
}

func rhCodeOutput(_ text: String, metadata: [String: MetadataValue] = [:], notice: String? = nil) -> ToolOutput {
    ToolOutput(text: text, preview: PreviewPayload(kind: .code, text: text), metadata: metadata, notice: notice)
}

/// JSON string literal with `JSON.stringify` escaping (non-ASCII kept as-is).
func rhJSONString(_ s: String) -> String {
    var out = "\""
    for scalar in s.unicodeScalars {
        switch scalar.value {
        case 0x22: out += "\\\""
        case 0x5C: out += "\\\\"
        case 0x08: out += "\\b"
        case 0x09: out += "\\t"
        case 0x0A: out += "\\n"
        case 0x0C: out += "\\f"
        case 0x0D: out += "\\r"
        case 0x00...0x1F: out += String(format: "\\u%04x", scalar.value)
        default: out.append(Character(scalar))
        }
    }
    return out + "\""
}

func rhShellQuoted(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

// MARK: - RequestSpec (web requestFrom / curlCommand / fetchCode / axiosCode / httpieCommand)

struct RhRequestSpec {
    var method: String
    var url: String
    var headers: [(String, String)] = []
    var body: String = ""

    mutating func setHeader(_ key: String, _ value: String) {
        if let i = headers.firstIndex(where: { $0.0 == key }) {
            headers[i] = (key, value)
        } else {
            headers.append((key, value))
        }
    }

    var headersObjectJSON: String {
        let inner = headers.map { "    \(rhJSONString($0.0)): \(rhJSONString($0.1))" }.joined(separator: ",\n")
        return "{\n\(inner)\n  }"
    }

    func metadata(extra: [String: MetadataValue] = [:]) -> [String: MetadataValue] {
        var m: [String: MetadataValue] = [
            "method": .string(method),
            "url": .string(url),
            "headerCount": .number(Double(headers.count)),
            "hasBody": .bool(!body.isEmpty),
        ]
        if !body.isEmpty { m["body"] = .string(body) }
        m["headers"] = .string(headers.map { "\($0.0): \($0.1)" }.joined(separator: "\n"))
        for (k, v) in extra { m[k] = v }
        return m
    }
}

func rhRequestFrom(_ input: ToolInput, slug: String) throws -> RhRequestSpec {
    var url = rhSopt(input, "url")
    if url.trimmingCharacters(in: .whitespaces).isEmpty, let text = input.text {
        try rhCheckSize(text, slug: slug)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { url = trimmed }
    }
    if url.isEmpty {
        throw EngineError.invalidInput(slug: slug, message: "A request URL is required.")
    }
    var spec = RhRequestSpec(method: "GET", url: url)
    spec.method = rhSopt(input, "method", "GET").uppercased()
    if spec.method.isEmpty { spec.method = "GET" }

    switch input.options.values["headers"] {
    case .string(let raw):
        for line in raw.components(separatedBy: .newlines) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty, line.contains(":") { spec.setHeader(key, value) }
        }
    case .list(let lines):
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { spec.setHeader(key, value) }
        }
    default:
        break
    }

    spec.body = rhSopt(input, "body")

    // Web has no auth option; Basic auth is added only when explicitly supplied.
    var auth = rhSopt(input, "auth")
    if auth.isEmpty {
        let user = rhSopt(input, "username")
        let pass = rhSopt(input, "password")
        if !user.isEmpty { auth = pass.isEmpty ? user : "\(user):\(pass)" }
    }
    if !auth.isEmpty,
       !spec.headers.contains(where: { $0.0.lowercased() == "authorization" }) {
        let token = Data(auth.utf8).base64EncodedString()
        spec.headers.append(("Authorization", "Basic \(token)"))
    }

    if rhBopt(input, "json", true), !spec.body.isEmpty,
       !spec.headers.contains(where: { $0.0.lowercased() == "content-type" }) {
        spec.headers.append(("Content-Type", "application/json"))
    }
    return spec
}

func rhCurlCommand(_ spec: RhRequestSpec) -> String {
    var parts = ["curl", "-X \(spec.method)", rhShellQuoted(spec.url)]
    for (k, v) in spec.headers { parts.append("-H '\(k): \(v)'") }
    if !spec.body.isEmpty { parts.append("-d \(rhShellQuoted(spec.body))") }
    return parts.joined(separator: " ")
}

func rhFetchCode(_ spec: RhRequestSpec) -> String {
    var initLines = ["  method: \(rhJSONString(spec.method))"]
    if !spec.headers.isEmpty { initLines.append("  headers: \(spec.headersObjectJSON)") }
    if !spec.body.isEmpty { initLines.append("  body: \(rhJSONString(spec.body))") }
    return "const response = await fetch(\(rhJSONString(spec.url)), {\n\(initLines.joined(separator: ",\n"))\n});\nconst data = await response.json();\nconsole.log(data);"
}

func rhAxiosCode(_ spec: RhRequestSpec) -> String {
    var lines = [
        "  \"method\": \(rhJSONString(spec.method.lowercased()))",
        "  \"url\": \(rhJSONString(spec.url))",
    ]
    if !spec.headers.isEmpty {
        let inner = spec.headers.map { "    \(rhJSONString($0.0)): \(rhJSONString($0.1))" }.joined(separator: ",\n")
        lines.append("  \"headers\": {\n\(inner)\n  }")
    }
    if !spec.body.isEmpty { lines.append("  \"data\": \(rhJSONString(spec.body))") }
    return "import axios from \"axios\";\n\nconst response = await axios({\n\(lines.joined(separator: ",\n"))\n});\nconsole.log(response.data);"
}

func rhHttpieCommand(_ spec: RhRequestSpec) -> String {
    var parts = ["http", spec.method.lowercased(), spec.url]
    for (k, v) in spec.headers { parts.append("\(k):\(v)") }
    if !spec.body.isEmpty { parts.append("--raw '\(spec.body)'") }
    return parts.joined(separator: " ")
}

func rhPythonCode(_ spec: RhRequestSpec) -> String {
    let headers = "{" + spec.headers.map { "\(rhJSONString($0.0)): \(rhJSONString($0.1))" }.joined(separator: ", ") + "}"
    var code = "import requests\n\nr = requests.\(spec.method.lowercased())(\(rhJSONString(spec.url)), headers=\(headers)"
    if !spec.body.isEmpty { code += ", data=\(rhJSONString(spec.body))" }
    return code + ")\nprint(r.json())"
}

func rhGoCode(_ spec: RhRequestSpec) -> String {
    let headerLines = spec.headers.map { "  req.Header.Set(\(rhJSONString($0.0)), \(rhJSONString($0.1)))" }.joined(separator: "\n")
    return "package main\n\nimport (\n  \"fmt\"\n  \"net/http\"\n)\n\nfunc main() {\n  req, _ := http.NewRequest(\(rhJSONString(spec.method)), \(rhJSONString(spec.url)), nil)\n\(headerLines)\n  res, err := http.DefaultClient.Do(req)\n  fmt.Println(res, err)\n}"
}

func rhPhpCode(_ spec: RhRequestSpec) -> String {
    var code = "<?php\n$ch = curl_init(\(rhJSONString(spec.url)));\ncurl_setopt($ch, CURLOPT_CUSTOMREQUEST, \(rhJSONString(spec.method)));\n"
    if !spec.body.isEmpty { code += "curl_setopt($ch, CURLOPT_POSTFIELDS, \(rhJSONString(spec.body)));\n" }
    return code + "curl_setopt($ch, CURLOPT_RETURNTRANSFER, true);\necho curl_exec($ch);"
}

// MARK: - curl parsing (web parseCurl, plus --url)

func rhParseCurl(_ command: String, slug: String) throws -> RhRequestSpec {
    let joined = command
        .replacingOccurrences(of: "\\\r\n", with: " ")
        .replacingOccurrences(of: "\\\n", with: " ")
    let pattern = "(?:'[^']*'|\"[^\"]*\"|\\S)+"
    let regex = try NSRegularExpression(pattern: pattern)
    let ns = joined as NSString
    let tokens = regex.matches(in: joined, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }

    func strip(_ t: String) -> String {
        var s = t
        if s.hasPrefix("'") || s.hasPrefix("\"") { s.removeFirst() }
        if s.hasSuffix("'") || s.hasSuffix("\"") { s.removeLast() }
        return s
    }

    var spec = RhRequestSpec(method: "GET", url: "")
    var i = 0
    while i < tokens.count {
        let token = strip(tokens[i])
        if token == "curl" { i += 1; continue }
        if (token == "-X" || token == "--request"), i + 1 < tokens.count {
            spec.method = strip(tokens[i + 1]); i += 2; continue
        }
        if (token == "-H" || token == "--header"), i + 1 < tokens.count {
            let header = strip(tokens[i + 1])
            if let colon = header.firstIndex(of: ":"), header.distance(from: header.startIndex, to: colon) > 0 {
                let key = String(header[..<colon]).trimmingCharacters(in: .whitespaces)
                let value = String(header[header.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                spec.setHeader(key, value)
            }
            i += 2; continue
        }
        if (token == "-d" || token == "--data" || token == "--data-raw" || token == "--data-ascii" || token == "--json"), i + 1 < tokens.count {
            spec.body = strip(tokens[i + 1]); i += 2; continue
        }
        if (token == "--url"), i + 1 < tokens.count {
            spec.url = strip(tokens[i + 1]); i += 2; continue
        }
        if token.lowercased().hasPrefix("http://") || token.lowercased().hasPrefix("https://") {
            spec.url = token
        }
        i += 1
    }
    if spec.url.isEmpty {
        throw EngineError.invalidInput(slug: slug, message: "No URL found in the cURL command.")
    }
    spec.method = spec.method.uppercased()
    if spec.method.isEmpty { spec.method = "GET" }
    return spec
}

// MARK: - Generator engines

struct RequestGeneratorEngine: ToolEngine {
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        let slug = input.slug
        let spec = try rhRequestFrom(input, slug: slug)
        let code: String
        switch slug {
        case "axios-generator": code = rhAxiosCode(spec)
        case "curl-generator": code = rhCurlCommand(spec)
        case "fetch-generator": code = rhFetchCode(spec)
        case "httpie-generator": code = rhHttpieCommand(spec)
        default: code = rhFetchCode(spec)
        }
        await progress.report(1, "Generating")
        return rhCodeOutput(code, metadata: spec.metadata())
    }
}

struct CurlConverterEngine: ToolEngine {
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        let slug = "curl-converter"
        let command = try rhRequiredText(input, slug: slug)
        let spec = try rhParseCurl(command, slug: slug)
        var target = rhSopt(input, "target", "fetch").lowercased()
        if target == slug || target.isEmpty { target = "fetch" }
        let code: String
        switch target {
        case "axios": code = rhAxiosCode(spec)
        case "python": code = rhPythonCode(spec)
        case "go": code = rhGoCode(spec)
        case "php": code = rhPhpCode(spec)
        case "curl": code = rhCurlCommand(spec)
        case "httpie": code = rhHttpieCommand(spec)
        default: code = rhFetchCode(spec)
        }
        await progress.report(1, "Converting")
        return rhCodeOutput(code, metadata: spec.metadata(extra: ["target": .string(target)]))
    }
}
