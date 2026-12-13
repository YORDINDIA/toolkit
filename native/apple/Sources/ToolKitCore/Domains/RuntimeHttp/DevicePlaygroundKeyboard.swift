import Foundation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - browser-info (native app/OS/device; never impersonates a browser)

struct BrowserInfoEngine: ToolEngine {
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        let info = Bundle.main.infoDictionary ?? [:]
        let appName = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String) ?? "ToolKit"
        let appVersion = (info["CFBundleShortVersionString"] as? String)
            ?? (info["CFBundleVersion"] as? String) ?? "unknown"

        let process = ProcessInfo.processInfo
        let osVersion = process.operatingSystemVersion
        let osString = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"

        var deviceModel = "unavailable"
        var deviceName = "unavailable"
        var systemName = process.operatingSystemVersionString
        #if canImport(UIKit)
        deviceModel = UIDevice.current.model
        deviceName = UIDevice.current.name
        systemName = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        #endif

        #if arch(arm64)
        let arch = "arm64"
        #elseif arch(x86_64)
        let arch = "x86_64"
        #elseif arch(arm64_32)
        let arch = "arm64_32"
        #else
        let arch = "unknown"
        #endif

        let fields: [(String, String)] = [
            ("app", appName),
            ("appVersion", appVersion),
            ("system", systemName),
            ("osVersion", osString),
            ("deviceModel", deviceModel),
            ("deviceName", deviceName),
            ("architecture", arch),
            ("processorCount", String(process.processorCount)),
            ("physicalMemoryMB", String(process.physicalMemory / (1024 * 1024))),
            ("language", Locale.current.identifier.components(separatedBy: "_").first ?? "unknown"),
            ("locale", Locale.current.identifier),
        ]
        let text = fields.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        var metadata: [String: MetadataValue] = [:]
        for (k, v) in fields { metadata[k] = .string(v) }
        await progress.report(1, "Done")
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .text, text: text),
            metadata: metadata,
            notice: "This reports the native app, OS, and device. ToolKit cannot impersonate a web browser, so no browser user-agent, screen, or viewport values are reported."
        )
    }
}

// MARK: - user-agent parser (web parseUa semantics)

struct UserAgentEngine: ToolEngine {
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let slug = "user-agent"
        let raw = try rhRequiredText(input, slug: slug)
        let ua = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ua.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "A user-agent string is required.")
        }

        func contains(_ needle: String) -> Bool { ua.contains(needle) }
        func matches(_ pattern: String) -> Bool {
            ua.range(of: pattern, options: .regularExpression) != nil
        }

        let browser: String
        if contains("Edg/") { browser = "Edge" }
        else if contains("OPR/") { browser = "Opera" }
        else if contains("Firefox/") { browser = "Firefox" }
        else if contains("Chrome/") { browser = "Chrome" }
        else if contains("Safari/") { browser = "Safari" }
        else { browser = "Unknown" }

        let os: String
        if contains("Windows NT") { os = "Windows" }
        else if contains("Android") { os = "Android" }
        else if matches("iPhone|iPad") { os = "iOS" }
        else if contains("Mac OS X") { os = "macOS" }
        else if contains("Linux") { os = "Linux" }
        else { os = "Unknown" }

        let engine: String
        if contains("AppleWebKit") { engine = "WebKit / Blink" }
        else if contains("Gecko") { engine = "Gecko" }
        else { engine = "Unknown" }

        var version = "unknown"
        if let r = ua.range(of: "(?:Chrome|Firefox|Version|Edg|OPR)/([\\d.]+)", options: .regularExpression) {
            let matched = String(ua[r])
            if let slash = matched.firstIndex(of: "/") {
                version = String(matched[matched.index(after: slash)...])
            }
        }

        let mobile = matches("Mobile|Android|iPhone")
        let device = mobile ? "Mobile" : "Desktop"

        let text = [
            "Browser: \(browser)",
            "Version: \(version)",
            "OS: \(os)",
            "Engine: \(engine)",
            "Device: \(device)",
        ].joined(separator: "\n")
        let metadata: [String: MetadataValue] = [
            "browser": .string(browser),
            "version": .string(version),
            "os": .string(os),
            "engine": .string(engine),
            "device": .string(device),
        ]
        return ToolOutput(text: text, preview: PreviewPayload(kind: .text, text: text), metadata: metadata)
    }
}

// MARK: - Playgrounds (editor only; no execution)

struct PlaygroundEngine: ToolEngine {
    let language: String

    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        let slug = input.slug
        let raw = try rhRequiredText(input, slug: slug)
        let formatted = Self.format(raw)
        let mode = rhSopt(input, "mode", "preview")
        var metadata: [String: MetadataValue] = [
            "language": .string(language),
            "mode": .string(mode),
            "safariHandoff": .string("Save the source as a file and open it in Safari to preview it. ToolKit does not run it."),
        ]
        let markup = rhSopt(input, "markup")
        if !markup.isEmpty { metadata["markup"] = .string(markup) }
        await progress.report(1, "Done")
        return ToolOutput(
            text: formatted,
            preview: PreviewPayload(kind: .text, text: formatted, caption: "\(language) source"),
            metadata: metadata,
            notice: "No in-app execution. HTML/CSS/JavaScript does not run in ToolKit. Open the source in Safari to preview it."
        )
    }

    /// Normalize line endings, trim trailing spaces per line, drop blank
    /// edge lines, end with one newline. No execution, no reformatting of
    /// indentation beyond that.
    static func format(_ raw: String) -> String {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n").map {
            $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        if lines.isEmpty { return "" }
        return lines.joined(separator: "\n") + "\n"
    }
}

// MARK: - keyboard-tester

/// Accepted input (documented in the worker report):
/// 1. JSON array of event objects, or a single JSON object
///    (web KeyCapture keys: type, key, code, keyCode, location, repeat,
///     ctrlKey, metaKey, altKey, shiftKey, at).
/// 2. JSON Lines: one such object per line.
/// 3. TSV log lines from the web downloadLog: `at<TAB>type<TAB>key=X<TAB>code=Y`.
/// 4. Plain lines: `key=X code=Y keyCode=N loc=N ctrl=true ...`
///    or a bare token per line treated as the key name.
struct RhKeyEvent {
    var type: String = "keydown"
    var key: String = ""
    var code: String = ""
    var keyCode: Int = 0
    var location: Int = 0
    var isRepeat: Bool = false
    var ctrl: Bool = false
    var meta: Bool = false
    var alt: Bool = false
    var shift: Bool = false
    var at: String = ""
}

struct KeyboardTesterEngine: ToolEngine {
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        let slug = "keyboard-tester"

        var events: [RhKeyEvent] = []
        if let text = input.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try rhCheckSize(text, slug: slug)
            events = try Self.parse(text, slug: slug)
        } else if let f = input.files.first, let s = String(data: f.data, encoding: .utf8),
                  !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            events = try Self.parse(s, slug: slug)
        } else if !rhSopt(input, "key").isEmpty || !rhSopt(input, "code").isEmpty {
            // Single event handed off via options (web runSnapshot shape).
            var e = RhKeyEvent()
            e.key = rhSopt(input, "key")
            e.code = rhSopt(input, "code")
            e.ctrl = rhBopt(input, "ctrlKey", false)
            e.meta = rhBopt(input, "metaKey", false)
            e.alt = rhBopt(input, "altKey", false)
            e.shift = rhBopt(input, "shiftKey", false)
            events = [e]
        }

        await progress.report(1, "Done")

        guard let last = events.last else {
            let shortcuts = [
                "Cmd/Ctrl + Enter: Run tool",
                "Cmd/Ctrl + K: Command palette",
                "Cmd/Ctrl + S: Save",
                "Cmd/Ctrl + O: Open",
                "Shift + ?: Shortcuts",
                "/: Focus search",
                "Esc: Cancel",
            ]
            let text = "Event count: 0\n" + shortcuts.joined(separator: "\n")
            return ToolOutput(
                text: text,
                preview: PreviewPayload(kind: .text, text: text),
                metadata: ["eventCount": .number(0)],
                notice: "No key events were supplied. Supply recorded events as JSON, JSON Lines, TSV log lines, or plain lines. The shell surface owns live key capture."
            )
        }

        var sequence = ""
        for e in events where e.type == "keydown" {
            if e.key == "Space" { sequence += " " }
            else if e.key.count == 1 { sequence += e.key }
        }

        let location = Self.locationLabel(last.location)
        var lines: [String] = []
        for (i, e) in events.enumerated() {
            lines.append("\(i + 1). \(e.type) key=\(e.key) code=\(e.code) keyCode=\(e.keyCode) location=\(Self.locationLabel(e.location)) ctrl=\(e.ctrl) meta=\(e.meta) alt=\(e.alt) shift=\(e.shift)\(e.at.isEmpty ? "" : " at=\(e.at)")")
        }
        let summary = [
            "Event count: \(events.count)",
            "Last key: \(last.key)",
            "Last code: \(last.code)",
            "Last keyCode: \(last.keyCode)",
            "Last type: \(last.type)",
            "Location: \(location)",
            "Modifiers: meta=\(last.meta) ctrl=\(last.ctrl) alt=\(last.alt) shift=\(last.shift)",
            "Sequence: \(sequence)",
        ].joined(separator: "\n")
        let text = summary + "\n\n" + lines.joined(separator: "\n")

        let metadata: [String: MetadataValue] = [
            "eventCount": .number(Double(events.count)),
            "lastKey": .string(last.key),
            "lastCode": .string(last.code),
            "lastType": .string(last.type),
            "lastKeyCode": .number(Double(last.keyCode)),
            "location": .string(location),
            "sequence": .string(sequence),
            "meta": .bool(last.meta),
            "ctrl": .bool(last.ctrl),
            "alt": .bool(last.alt),
            "shift": .bool(last.shift),
        ]
        return ToolOutput(text: text, preview: PreviewPayload(kind: .text, text: text), metadata: metadata)
    }

    static func locationLabel(_ loc: Int) -> String {
        switch loc {
        case 1: return "Left"
        case 2: return "Right"
        case 3: return "Numpad"
        default: return "Standard"
        }
    }

    static func parse(_ text: String, slug: String) throws -> [RhKeyEvent] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            if let events = parseJSON(trimmed) { return events }
            // fall through to JSON Lines when whole-doc parse fails
        }
        var events: [RhKeyEvent] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("{"), let one = parseJSON(line) {
                events.append(contentsOf: one)
                continue
            }
            if line.contains("\t") {
                events.append(parseTSV(line))
                continue
            }
            events.append(parsePlain(line))
        }
        if events.isEmpty {
            throw EngineError.invalidInput(slug: slug, message: "No key events could be parsed. Supply JSON events, JSON Lines, TSV log lines, or 'key=X code=Y' lines.")
        }
        return events
    }

    static func parseJSON(_ text: String) -> [RhKeyEvent]? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        func event(_ dict: [String: Any]) -> RhKeyEvent {
            var e = RhKeyEvent()
            e.type = (dict["type"] as? String) ?? "keydown"
            e.key = (dict["key"] as? String) ?? ""
            if e.key == " " { e.key = "Space" }
            e.code = (dict["code"] as? String) ?? ""
            if let n = dict["keyCode"] as? NSNumber { e.keyCode = n.intValue }
            if let n = dict["location"] as? NSNumber { e.location = n.intValue }
            e.isRepeat = (dict["repeat"] as? Bool) ?? false
            e.ctrl = (dict["ctrlKey"] as? Bool) ?? (dict["ctrl"] as? Bool) ?? false
            e.meta = (dict["metaKey"] as? Bool) ?? (dict["meta"] as? Bool) ?? false
            e.alt = (dict["altKey"] as? Bool) ?? (dict["alt"] as? Bool) ?? false
            e.shift = (dict["shiftKey"] as? Bool) ?? (dict["shift"] as? Bool) ?? false
            e.at = (dict["at"] as? String) ?? ""
            // KeyboardEvent handoff shape nests no modifiers; flat keys above.
            return e
        }
        if let arr = obj as? [[String: Any]] { return arr.map(event) }
        if let dict = obj as? [String: Any] { return [event(dict)] }
        return nil
    }

    static func parseTSV(_ line: String) -> RhKeyEvent {
        var e = RhKeyEvent()
        let parts = line.components(separatedBy: "\t")
        if parts.count > 0 { e.at = parts[0] }
        if parts.count > 1 { e.type = parts[1] }
        for part in parts.dropFirst(2) {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            switch String(kv[0]) {
            case "key": e.key = String(kv[1])
            case "code": e.code = String(kv[1])
            default: break
            }
        }
        return normalize(e)
    }

    static func parsePlain(_ line: String) -> RhKeyEvent {
        var e = RhKeyEvent()
        let tokens = line.split(separator: " ").map(String.init)
        var sawKeyValue = false
        for token in tokens {
            let kv = token.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            sawKeyValue = true
            let value = String(kv[1])
            switch String(kv[0]) {
            case "key": e.key = value
            case "code": e.code = value
            case "keyCode": e.keyCode = Int(value) ?? 0
            case "location", "loc": e.location = Int(value) ?? 0
            case "type": e.type = value
            case "ctrl", "ctrlKey": e.ctrl = value == "true"
            case "meta", "metaKey": e.meta = value == "true"
            case "alt", "altKey": e.alt = value == "true"
            case "shift", "shiftKey": e.shift = value == "true"
            default: break
            }
        }
        if !sawKeyValue {
            e.key = tokens.first ?? line
        }
        return normalize(e)
    }

    static func normalize(_ e: RhKeyEvent) -> RhKeyEvent {
        var e = e
        if e.key == " " { e.key = "Space" }
        return e
    }
}
