import Foundation
import CryptoKit

// Shared limits and primitives for the files package (spec section 7).
enum FxLimits {
    static let maxTextBytes = 10 * 1024 * 1024
    static let maxFileBytes = 500 * 1024 * 1024
    static let maxFolderFiles = 1_000
    static let maxFolderBytes = 1_073_741_824
    static let maxZipEntries = 100_000
    static let maxExtractedBytes = 1_073_741_824
}

func fxInvalid(_ slug: String, _ message: String) -> EngineError {
    .invalidInput(slug: slug, message: message)
}

func fxCheckText(_ input: ToolInput) throws {
    if let text = input.text, text.utf8.count > FxLimits.maxTextBytes {
        throw EngineError.tooLarge(slug: input.slug, message: "Text input is larger than 10 MiB.")
    }
}

func fxCheckFile(_ file: NamedBytes, slug: String) throws {
    if file.data.count > FxLimits.maxFileBytes {
        throw EngineError.tooLarge(slug: slug, message: "This file is larger than 500 MB.")
    }
}

func fxCheckFiles(_ input: ToolInput) throws {
    try fxCheckText(input)
    for file in input.files { try fxCheckFile(file, slug: input.slug) }
}

/// Folder-scope limits from the spec: 1,000 files or 1 GB total.
func fxCheckFolder(_ input: ToolInput) throws {
    try fxCheckFiles(input)
    if input.files.count > FxLimits.maxFolderFiles {
        throw EngineError.tooLarge(slug: input.slug, message: "This folder has more than 1,000 files. The limit is 1,000 files.")
    }
    let total = input.files.reduce(0) { $0 + $1.data.count }
    if total > FxLimits.maxFolderBytes {
        throw EngineError.tooLarge(slug: input.slug, message: "This folder is larger than 1 GB. The limit is 1 GB total.")
    }
}

func fxHumanBytes(_ n: Int) -> String {
    if n < 0 { return "0 B" }
    let units = ["B", "KB", "MB", "GB"]
    var value = Double(n)
    var index = 0
    while value >= 1024 && index < units.count - 1 {
        value /= 1024
        index += 1
    }
    return index == 0 ? "\(n) B" : String(format: "%.1f %@", value, units[index])
}

func fxExt(_ name: String) -> String {
    guard let dot = name.lastIndex(of: ".") else { return "" }
    let ext = name[name.index(after: dot)...]
    return ext.isEmpty ? "" : String(ext).lowercased()
}

func fxExtToMime(_ ext: String) -> String? {
    let map: [String: String] = [
        "txt": "text/plain", "md": "text/markdown", "csv": "text/csv", "json": "application/json",
        "xml": "application/xml", "html": "text/html", "htm": "text/html", "css": "text/css",
        "js": "text/javascript", "ts": "text/typescript", "png": "image/png", "jpg": "image/jpeg",
        "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp", "svg": "image/svg+xml",
        "pdf": "application/pdf", "zip": "application/zip", "gz": "application/gzip",
        "mp3": "audio/mpeg", "wav": "audio/wav", "mp4": "video/mp4", "webm": "video/webm",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "bmp": "image/bmp", "tif": "image/tiff", "tiff": "image/tiff", "ico": "image/x-icon",
        "ogg": "audio/ogg", "7z": "application/x-7z-compressed", "rar": "application/vnd.rar",
        "tar": "application/x-tar", "avif": "image/avif", "mov": "video/quicktime",
        "avi": "video/x-msvideo", "rtf": "application/rtf", "log": "text/plain",
        "sh": "text/x-shellscript", "py": "text/x-python", "swift": "text/x-swift",
        "yaml": "application/yaml", "yml": "application/yaml", "toml": "application/toml",
    ]
    return map[ext.lowercased().hasPrefix(".") ? String(ext.dropFirst()) : ext.lowercased()]
}

func fxGuessMime(_ name: String) -> String {
    fxExtToMime(fxExt(name)) ?? "application/octet-stream"
}

/// Declared type: the input type identifier, falling back to the extension map.
func fxDeclaredType(_ file: NamedBytes) -> String {
    if let id = file.typeIdentifier, !id.isEmpty { return id }
    return fxExtToMime(fxExt(file.name)) ?? "unknown"
}

func fxSHA256(_ data: Data) -> String {
    var hasher = SHA256()
    hasher.update(data: data)
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

func fxSHA512(_ data: Data) -> String {
    var hasher = SHA512()
    hasher.update(data: data)
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

func fxHexDump(_ data: Data, offset: Int = 0, length: Int = 4096) -> String {
    let start = max(0, offset)
    let end = min(data.count, start + max(0, length))
    if start >= end { return "" }
    var lines: [String] = []
    var index = start
    while index < end {
        let chunkEnd = min(index + 16, end)
        let chunk = [UInt8](data[index..<chunkEnd])
        let bytesText = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
        let padded = bytesText + String(repeating: " ", count: max(0, 47 - bytesText.count))
        let ascii = chunk.map { ($0 >= 32 && $0 <= 126) ? String(Character(UnicodeScalar($0))) : "." }.joined()
        lines.append(String(format: "%08x  %@  |%@|", index, padded, ascii))
        index = chunkEnd
    }
    return lines.joined(separator: "\n")
}

struct FxSignature {
    var mime: String
    var label: String
    var confidence: String
}

private func fxHasPrefix(_ data: Data, _ bytes: [UInt8], offset: Int = 0) -> Bool {
    guard data.count >= offset + bytes.count else { return false }
    for i in 0..<bytes.count where data[data.index(data.startIndex, offsetBy: offset + i)] != bytes[i] { return false }
    return true
}

private func fxASCII(_ data: Data, offset: Int, length: Int) -> String {
    guard data.count > offset else { return "" }
    let slice = data[data.index(data.startIndex, offsetBy: offset)..<data.index(data.startIndex, offsetBy: min(data.count, offset + length))]
    return String(bytes: [UInt8](slice), encoding: .ascii) ?? ""
}

/// Magic-byte detection matching the web signature table, plus office ZIP
/// containers, media variants, and extra container formats.
func fxDetectSignature(_ data: Data) -> FxSignature? {
    func sig(_ mime: String, _ label: String, _ confidence: String = "high") -> FxSignature {
        FxSignature(mime: mime, label: label, confidence: confidence)
    }
    if fxHasPrefix(data, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) { return sig("image/png", "PNG image") }
    if fxHasPrefix(data, [0xff, 0xd8, 0xff]) { return sig("image/jpeg", "JPEG image") }
    if fxHasPrefix(data, [0x47, 0x49, 0x46, 0x38]) { return sig("image/gif", "GIF image") }
    if fxHasPrefix(data, [0x52, 0x49, 0x46, 0x46]) {
        let kind = fxASCII(data, offset: 8, length: 4)
        if kind == "WAVE" { return sig("audio/x-wav", "WAV audio") }
        if kind == "AVI " { return sig("video/x-msvideo", "AVI video") }
        if kind == "WEBP" { return sig("image/webp", "RIFF container (often WebP/WAV/AVI)") }
        return sig("image/webp", "RIFF container (often WebP/WAV/AVI)")
    }
    if fxHasPrefix(data, [0x25, 0x50, 0x44, 0x46, 0x2d]) { return sig("application/pdf", "PDF document") }
    if fxHasPrefix(data, [0x50, 0x4b, 0x03, 0x04]) {
        // Office formats are ZIP containers; identify by member paths.
        if let names = try? FxZip.listNames(data) {
            if names.contains(where: { $0.hasPrefix("word/") }) {
                return sig("application/vnd.openxmlformats-officedocument.wordprocessingml.document", "Word document (ZIP)")
            }
            if names.contains(where: { $0.hasPrefix("xl/") }) {
                return sig("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "Excel spreadsheet (ZIP)")
            }
            if names.contains(where: { $0.hasPrefix("ppt/") }) {
                return sig("application/vnd.openxmlformats-officedocument.presentationml.presentation", "PowerPoint presentation (ZIP)")
            }
        }
        return sig("application/zip", "ZIP archive")
    }
    if fxHasPrefix(data, [0x1f, 0x8b]) { return sig("application/gzip", "GZIP stream") }
    if fxHasPrefix(data, [0x7f, 0x45, 0x4c, 0x46]) { return sig("application/x-elf", "ELF executable") }
    if fxHasPrefix(data, [0x4d, 0x5a]) { return sig("application/x-dosexec", "Windows executable") }
    if fxHasPrefix(data, [0xcf, 0xd0, 0xe1, 0xa1, 0xb1, 0x1a, 0xe1]) {
        return sig("application/x-ole-storage", "OLE compound (DOC/XLS/PPT)")
    }
    if fxHasPrefix(data, [0xcf, 0x12, 0x20, 0x8b]) {
        return sig("application/x-ole-storage", "OLE compound (DOC/XLS/PPT)")
    }
    if fxHasPrefix(data, [0x00, 0x00, 0x01, 0x00]) { return sig("image/x-icon", "ICO image") }
    if fxHasPrefix(data, [0x66, 0x74, 0x79, 0x70], offset: 4) { return sig("video/mp4", "ISO BMFF media") }
    if fxHasPrefix(data, [0x4f, 0x67, 0x67, 0x53]) { return sig("audio/ogg", "Ogg stream") }
    if fxHasPrefix(data, [0x49, 0x44, 0x33]) { return sig("audio/mpeg", "MP3 with ID3") }
    if data.count >= 2 {
        let b0 = data[data.startIndex], b1 = data[data.index(after: data.startIndex)]
        if b0 == 0xff && (b1 == 0xfb || b1 == 0xf3 || b1 == 0xf2 || b1 == 0xfd || b1 == 0xff) {
            return sig("audio/mpeg", "MP3 frame")
        }
    }
    if fxHasPrefix(data, [0x49, 0x49, 0x2a, 0x00]) || fxHasPrefix(data, [0x4d, 0x4d, 0x00, 0x2a]) {
        return sig("image/tiff", "TIFF image")
    }
    if fxHasPrefix(data, [0x42, 0x4d]) { return sig("image/bmp", "BMP image") }
    if fxHasPrefix(data, [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07]) { return sig("application/vnd.rar", "RAR archive") }
    if fxHasPrefix(data, [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c]) { return sig("application/x-7z-compressed", "7-Zip archive") }
    if fxASCII(data, offset: 257, length: 5) == "ustar" { return sig("application/x-tar", "tar archive") }
    if fxHasPrefix(data, Array("SQLite format 3\u{0}".utf8)) { return sig("application/x-sqlite3", "SQLite database") }
    if fxHasPrefix(data, [0xca, 0xfe, 0xba, 0xbe]) { return sig("application/java-vm", "Java class file") }
    if fxHasPrefix(data, [0xfe, 0xed, 0xfa, 0xce]) || fxHasPrefix(data, [0xfe, 0xed, 0xfa, 0xcf])
        || fxHasPrefix(data, [0xce, 0xfa, 0xed, 0xfe]) || fxHasPrefix(data, [0xcf, 0xfa, 0xed, 0xfe]) {
        return sig("application/x-mach-binary", "Mach-O executable")
    }
    if fxHasPrefix(data, [0x7b, 0x22]) || fxHasPrefix(data, [0x5b, 0x22]) {
        return sig("application/json", "JSON data")
    }
    if fxHasPrefix(data, [0x3c, 0x3f, 0x78, 0x6d, 0x6c]) { return sig("application/xml", "XML declaration") }
    let head = fxASCII(data, offset: 0, length: 32).lowercased()
    if head.hasPrefix("<!doctype html") { return sig("text/html", "HTML doctype") }
    if head.hasPrefix("<html") { return sig("text/html", "HTML document") }
    if fxIsTextSample(data) { return sig("text/plain", "Plain text", "medium") }
    return nil
}

/// Text fallback: valid UTF-8 with no control characters besides tab/CR/LF.
/// The web version accepts only printable ASCII; UTF-8 text is accepted here
/// so non-ASCII text files are not reported as unknown.
func fxIsTextSample(_ data: Data) -> Bool {
    if data.isEmpty { return false }
    var sample = Data(data.prefix(4096))
    if sample.contains(0) { return false }
    // A 4096-byte cut can split a multi-byte scalar; drop up to 3 tail bytes
    // so valid UTF-8 text is not rejected for a truncated final character.
    var text: String?
    for _ in 0...3 {
        if let decoded = String(data: sample, encoding: .utf8) {
            text = decoded
            break
        }
        if sample.isEmpty { break }
        sample.removeLast()
    }
    guard let text else { return false }
    for scalar in text.unicodeScalars {
        if scalar == "\t" || scalar == "\n" || scalar == "\r" { continue }
        if scalar.value < 0x20 || scalar.value == 0x7f { return false }
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
}

func fxJSONEscape(_ string: String) -> String {
    var out = "\""
    for scalar in string.unicodeScalars {
        switch scalar {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default:
            if scalar.value < 0x20 {
                out += String(format: "\\u%04x", scalar.value)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
    }
    return out + "\""
}

func fxOptHas(_ input: ToolInput, _ key: String) -> Bool {
    input.options.values[key] != nil
}

func fxOptInt(_ input: ToolInput, _ key: String, _ fallback: Int) -> Int {
    if let value = input.options.values[key] {
        if let number = value.doubleValue { return Int(number) }
        if let string = value.stringValue, let parsed = Int(string.trimmingCharacters(in: .whitespaces)) {
            return parsed
        }
    }
    return fallback
}

func fxOptBool(_ input: ToolInput, _ key: String, _ fallback: Bool) -> Bool {
    if let value = input.options.values[key] {
        if let flag = value.boolValue { return flag }
        if let string = value.stringValue {
            let lowered = string.lowercased()
            if lowered == "false" || lowered == "0" || lowered == "no" { return false }
            if lowered == "true" || lowered == "1" || lowered == "yes" { return true }
        }
    }
    return fallback
}

/// Names already present get " 2", " 3", ... before the extension.
func fxDedupNames(_ names: [String]) -> [String] {
    var seen: [String: Int] = [:]
    return names.map { name in
        let count = (seen[name] ?? 0) + 1
        seen[name] = count
        if count == 1 { return name }
        let dot = name.lastIndex(of: ".")
        if let dot, dot > name.startIndex {
            return String(name[..<dot]) + " \(count)" + String(name[dot...])
        }
        return name + " \(count)"
    }
}

func fxBaseName(_ path: String) -> String {
    let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
    guard let slash = trimmed.lastIndex(of: "/") else { return trimmed }
    let base = String(trimmed[trimmed.index(after: slash)...])
    return base.isEmpty ? trimmed : base
}
