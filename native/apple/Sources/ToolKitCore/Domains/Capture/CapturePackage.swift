import Foundation

public enum CapturePackage {
    public static func engines() -> [String: any ToolEngine] {
        [
            "qr-scanner": QrScannerEngine(),
            "screen-recorder": ScreenRecorderEngine(),
            "voice-recorder": VoiceRecorderEngine(),
            "webcam-photo": WebcamPhotoEngine(),
            "webcam-recorder": WebcamRecorderEngine(),
        ]
    }
}

// MARK: - Shared limits and options

public enum CaptureLimits {
    public static let maxMediaBytes = 500 * 1024 * 1024
    public static let maxMediaSeconds: Double = 30 * 60
    public static let maxImagePixels = 40_000_000
    public static let maxTextBytes = 10 * 1024 * 1024

    public static func validateMediaBytes(_ bytes: Int, slug: String) throws {
        if bytes > maxMediaBytes {
            throw EngineError.tooLarge(slug: slug, message: "File exceeds the 500 MB media limit.")
        }
    }
    public static func validateDuration(seconds: Double, slug: String) throws {
        if seconds > maxMediaSeconds {
            throw EngineError.tooLarge(slug: slug, message: "Media exceeds the 30 minute limit.")
        }
    }
    public static func validatePixels(width: Int, height: Int, slug: String) throws {
        if width > 0, height > 0, width * height > maxImagePixels {
            throw EngineError.tooLarge(slug: slug, message: "Image exceeds the 40 megapixel decoded limit.")
        }
    }
    public static func validateTextBytes(_ bytes: Int, slug: String) throws {
        if bytes > maxTextBytes {
            throw EngineError.tooLarge(slug: slug, message: "Input exceeds the 10 MiB limit.")
        }
    }
}

func capString(_ input: ToolInput, _ key: String, _ fallback: String = "") -> String {
    let v = input.options.string(key, default: "")
    return v.isEmpty ? fallback : v
}

func capDouble(_ input: ToolInput, _ key: String, _ fallback: Double) -> Double {
    guard let v = input.options.values[key]?.doubleValue, v.isFinite else { return fallback }
    return v
}

func capHas(_ input: ToolInput, _ key: String) -> Bool {
    input.options.values[key] != nil
}

func capBool(_ input: ToolInput, _ key: String, _ fallback: Bool) -> Bool {
    guard let v = input.options.values[key] else { return fallback }
    if case .bool(let b) = v { return b }
    if let d = v.doubleValue { return d != 0 }
    return fallback
}

func capBaseName(_ name: String) -> String {
    let url = URL(fileURLWithPath: name)
    let stem = url.deletingPathExtension().lastPathComponent
    return stem.isEmpty ? "capture" : stem
}

func capRound2(_ v: Double) -> Double { (v * 100) .rounded() / 100 }

func capDurationText(_ seconds: Double) -> String {
    let r = capRound2(max(0, seconds))
    return r.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(r)) : String(r)
}

// MARK: - QR payload parsing (pure, testable)

public enum QRPayloadKind: String, Sendable {
    case url, wifi, email, phone, sms, geo, contact, event, text
}

public struct ParsedQRPayload: Sendable, Equatable {
    public let kind: QRPayloadKind
    public let raw: String
    public let fields: [String: String]
    public var summary: String {
        switch kind {
        case .url: return fields["url"] ?? raw
        case .wifi:
            let ssid = fields["ssid"] ?? ""
            let enc = fields["encryption"] ?? ""
            return ssid.isEmpty ? "Wi-Fi network" : "Wi-Fi \(ssid.isEmpty ? "" : "\"\(ssid)\"")\(enc.isEmpty ? "" : " (\(enc))")"
        case .email: return fields["address"] ?? raw
        case .phone: return fields["number"] ?? raw
        case .sms: return fields["number"] ?? raw
        case .geo: return fields["coordinates"] ?? raw
        case .contact: return fields["name"] ?? "Contact card"
        case .event: return fields["summary"] ?? fields["title"] ?? raw
        case .text: return raw
        }
    }
}

public enum QRPayloadParser {
    public static func parse(_ rawInput: String) -> ParsedQRPayload {
        let raw = rawInput
        let lower = raw.lowercased()
        if lower.hasPrefix("wifi:") { return parseWifi(raw) }
        if lower.hasPrefix("begin:vcard") || lower.hasPrefix("begin:mecard") { return parseContact(raw) }
        if lower.hasPrefix("begin:vevent") { return parseEvent(raw) }
        if lower.hasPrefix("matmsg:") { return parseMatmsg(raw) }
        if lower.hasPrefix("mailto:") { return parseMailto(raw) }
        if lower.hasPrefix("tel:") { return .init(kind: .phone, raw: raw, fields: ["number": String(raw.dropFirst(4))]) }
        if lower.hasPrefix("smsto:") {
            let rest = String(raw.dropFirst(6))
            let number = rest.split(separator: ":", maxSplits: 1).first.map(String.init) ?? rest
            return .init(kind: .sms, raw: raw, fields: ["number": number])
        }
        if lower.hasPrefix("sms:") { return .init(kind: .sms, raw: raw, fields: ["number": String(raw.dropFirst(4))]) }
        if lower.hasPrefix("geo:") { return .init(kind: .geo, raw: raw, fields: ["coordinates": String(raw.dropFirst(4))]) }
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return .init(kind: .url, raw: raw, fields: ["url": raw])
        }
        if isEmail(raw) { return .init(kind: .email, raw: raw, fields: ["address": raw]) }
        return .init(kind: .text, raw: raw, fields: [:])
    }

    static func isEmail(_ s: String) -> Bool {
        let parts = s.split(separator: "@")
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        return parts[1].contains(".") && !s.contains(where: { $0.isWhitespace })
    }

    /// Splits a `KEY:value;KEY:value;` payload, honouring backslash escapes
    /// for `\;` `\,` `\:` `\"` `\\` (the WIFI:/MECARD quoting rules).
    static func keyValueFields(_ body: String) -> [String: String] {
        var fields: [String: String] = [:]
        var key = ""
        var value = ""
        var inValue = false
        var escaped = false
        func flush() {
            if inValue, !key.isEmpty { fields[key.uppercased()] = value }
            key = ""; value = ""; inValue = false
        }
        for ch in body {
            if escaped { if inValue { value.append(ch) } else { key.append(ch) }; escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == ":" && !inValue { inValue = true; continue }
            if ch == ";" { flush(); continue }
            if inValue { value.append(ch) } else { key.append(ch) }
        }
        flush()
        return fields
    }

    static func parseWifi(_ raw: String) -> ParsedQRPayload {
        let f = keyValueFields(String(raw.dropFirst(5)))
        var fields: [String: String] = [:]
        if let v = f["S"], !v.isEmpty { fields["ssid"] = v }
        if let v = f["T"], !v.isEmpty { fields["encryption"] = v }
        if let v = f["P"], !v.isEmpty { fields["password"] = v }
        if let v = f["H"] { fields["hidden"] = v.lowercased() == "true" || v == "1" ? "true" : "false" }
        return .init(kind: .wifi, raw: raw, fields: fields)
    }

    static func parseMatmsg(_ raw: String) -> ParsedQRPayload {
        let f = keyValueFields(String(raw.dropFirst(7)))
        var fields: [String: String] = [:]
        if let v = f["TO"], !v.isEmpty { fields["address"] = v }
        if let v = f["SUB"], !v.isEmpty { fields["subject"] = v }
        if let v = f["BODY"], !v.isEmpty { fields["body"] = v }
        return .init(kind: .email, raw: raw, fields: fields)
    }

    static func parseMailto(_ raw: String) -> ParsedQRPayload {
        let rest = String(raw.dropFirst(7))
        let parts = rest.split(separator: "?", maxSplits: 1)
        var fields: [String: String] = ["address": String(parts[0])]
        if parts.count > 1 {
            for pair in parts[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 {
                    let v = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                    fields[String(kv[0]).lowercased()] = v
                }
            }
        }
        return .init(kind: .email, raw: raw, fields: fields)
    }

    static func parseContact(_ raw: String) -> ParsedQRPayload {
        var fields: [String: String] = [:]
        for line in raw.components(separatedBy: CharacterSet.newlines) {
            let kv = line.split(separator: ":", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = String(kv[0]).uppercased()
                .split(separator: ";").first.map(String.init) ?? ""
            let value = String(kv[1]).trimmingCharacters(in: .whitespaces)
            if value.isEmpty { continue }
            switch key {
            case "FN", "N": if fields["name"] == nil { fields["name"] = value }
            case "ORG": fields["organization"] = value
            case "TEL": if fields["phone"] == nil { fields["phone"] = value }
            case "EMAIL": if fields["email"] == nil { fields["email"] = value }
            case "URL": fields["url"] = value
            default: break
            }
        }
        return .init(kind: .contact, raw: raw, fields: fields)
    }

    static func parseEvent(_ raw: String) -> ParsedQRPayload {
        var fields: [String: String] = [:]
        for line in raw.components(separatedBy: CharacterSet.newlines) {
            let kv = line.split(separator: ":", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = String(kv[0]).uppercased().split(separator: ";").first.map(String.init) ?? ""
            let value = String(kv[1]).trimmingCharacters(in: .whitespaces)
            if key == "SUMMARY" { fields["summary"] = value }
            if key == "DTSTART" { fields["start"] = value }
            if key == "DTEND" { fields["end"] = value }
        }
        return .init(kind: .event, raw: raw, fields: fields)
    }
}

// MARK: - Trim / format choice (pure, testable)

public struct MediaTrim: Sendable, Equatable {
    public let start: Double
    public let end: Double?
    public init(start: Double, end: Double?) { self.start = start; self.end = end }
    public func resolvedEnd(duration: Double) -> Double { end ?? duration }
    public var isTrimmedFromZero: Bool { start > 0 }
}

public enum CaptureTrim {
    public static func resolve(input: ToolInput, slug: String, duration: Double) throws -> MediaTrim {
        let startOpt = capHas(input, "start") ? capDouble(input, "start", 0) : 0
        let endOpt = capHas(input, "end") ? capDouble(input, "end", duration) : nil
        let trim = MediaTrim(start: max(0, startOpt), end: endOpt)
        if trim.start < 0 { throw EngineError.invalidInput(slug: slug, message: "Trim start must not be negative.") }
        let end = trim.resolvedEnd(duration: duration)
        if end <= trim.start {
            throw EngineError.invalidInput(slug: slug, message: "Trim end must be after trim start.")
        }
        if trim.start >= duration {
            throw EngineError.invalidInput(slug: slug, message: "Trim start is at or past the end of the media.")
        }
        if end > duration + 0.001 {
            throw EngineError.invalidInput(slug: slug, message: "Trim end is past the end of the media (\(capDurationText(duration))s).")
        }
        try CaptureLimits.validateDuration(seconds: end - trim.start, slug: slug)
        return trim
    }
}

public enum CaptureFormats {
    /// Native containers only. WebM is never produced or passed off as native.
    public static let voiceFormats = ["wav", "m4a"]
    public static let videoFormats = ["mp4", "mov"]

    public static func chooseVoice(requested: String, slug: String) throws -> String {
        let f = requested.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if f.isEmpty || f == "same" { return "wav" }
        if f == "webm" || f == "ogg" || f == "opus" {
            throw EngineError.unsupported(slug: slug, reason: "WebM/Ogg audio export is not supported by the native codecs. Use WAV or M4A.")
        }
        if voiceFormats.contains(f) { return f }
        throw EngineError.unsupported(slug: slug, reason: "Unsupported audio format '\(f)'. Use WAV or M4A.")
    }

    public static func chooseVideo(requested: String, slug: String) throws -> String {
        let f = requested.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if f.isEmpty || f == "same" { return "mp4" }
        if f == "webm" {
            throw EngineError.unsupported(slug: slug, reason: "WebM export is not supported by the native codecs. Use MP4 or MOV.")
        }
        if videoFormats.contains(f) { return f }
        throw EngineError.unsupported(slug: slug, reason: "Unsupported video format '\(f)'. Use MP4 or MOV.")
    }

    public static func videoBitrate(quality: String) -> Int {
        switch quality.lowercased() {
        case "low": return 1_000_000
        case "high": return 8_000_000
        default: return 3_000_000
        }
    }
}
