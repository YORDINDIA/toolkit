import Foundation

// Engines for the file-inspector impl family, batch-rename, and zip-tool.
// Text formats match the web engines in src/features/files/.

private func fxSlug(_ input: ToolInput) -> String { input.slug }

private func fxMode(_ input: ToolInput) -> String {
    if fxOptHas(input, "mode") {
        let mode = input.options.string("mode")
        if !mode.isEmpty { return mode }
    }
    switch input.slug {
    case "file-type-detector", "file-size-analyzer", "duplicate-files",
         "file-compare", "folder-inspector":
        return input.slug
    default:
        return "file-inspector"
    }
}

private func fxFirstFile(_ input: ToolInput, message: String) throws -> NamedBytes {
    guard let file = input.files.first else {
        throw fxInvalid(fxSlug(input), message)
    }
    return file
}

private func fxTable(_ headers: [String], _ rows: [[String]]) -> String {
    var lines = ["| " + headers.joined(separator: " | ") + " |",
                 "|" + headers.map { _ in " --- " }.joined(separator: "|") + "|"]
    lines.append(contentsOf: rows.map { "| " + $0.joined(separator: " | ") + " |" })
    return lines.joined(separator: "\n")
}

private func fxOut(_ text: String, kind: PreviewKind = .text, metadata: [String: MetadataValue] = [:],
                   files: [NamedBytes] = [], notice: String? = nil) -> ToolOutput {
    ToolOutput(text: text, preview: PreviewPayload(kind: kind, text: text), files: files, metadata: metadata, notice: notice)
}

// MARK: - file-inspector modes

private func fxInspector(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFiles(input)
    let file = try fxFirstFile(input, message: "Drop a file to inspect.")
    if progress.isCancelled { throw EngineError.cancelled }
    await progress.report(0.5, file.name)
    let sig = fxDetectSignature(file.data)
    let sha256 = fxSHA256(file.data)
    let sha512 = fxSHA512(file.data)
    let declared = fxDeclaredType(file)
    let text = fxTable(["Field", "Value"], [
        ["Name", file.name],
        ["Size", fxHumanBytes(file.data.count)],
        ["Declared type", declared],
        ["Detected type", sig?.mime ?? "unknown"],
        ["Signature", sig?.label ?? "unknown"],
        ["SHA-256", sha256],
        ["SHA-512", sha512],
        ["Extension MIME", fxExtToMime(fxExt(file.name)) ?? "unknown"],
    ])
    var jsonParts = [
        "\"name\":\(fxJSONEscape(file.name))",
        "\"size\":\(file.data.count)",
        "\"declaredType\":\(fxJSONEscape(declared))",
        "\"detected\":\(sig.map { "{\"mime\":\(fxJSONEscape($0.mime)),\"label\":\(fxJSONEscape($0.label)),\"confidence\":\(fxJSONEscape($0.confidence))}" } ?? "null")",
        "\"sha256\":\(fxJSONEscape(sha256))",
        "\"sha512\":\(fxJSONEscape(sha512))",
    ]
    if file.data.count <= 256 * 1024 {
        jsonParts.append("\"base64\":\(fxJSONEscape(Data(file.data.prefix(4096)).base64EncodedString()))")
    }
    var metadata: [String: MetadataValue] = [
        "bytes": .number(Double(file.data.count)),
        "detected": .string(sig?.mime ?? "unknown"),
        "name": .string(file.name),
        "size": .number(Double(file.data.count)),
        "sha256": .string(sha256),
        "json": .string("{" + jsonParts.joined(separator: ",") + "}"),
    ]
    if file.data.count <= 256 * 1024 {
        metadata["base64"] = .string(Data(file.data.prefix(4096)).base64EncodedString())
    }
    await progress.report(1, "Done")
    return ToolOutput(
        text: text,
        preview: PreviewPayload(kind: .text, text: fxHexDump(file.data, offset: 0, length: 512), caption: "First 512 bytes"),
        metadata: metadata)
}

private func fxTypeDetector(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFiles(input)
    _ = try fxFirstFile(input, message: "Drop a file to inspect.")
    var rowObjects: [String] = []
    var lines: [String] = []
    for (index, file) in input.files.enumerated() {
        if progress.isCancelled { throw EngineError.cancelled }
        let sample = Data(file.data.prefix(4096))
        let sig = fxDetectSignature(sample)
        let label = sig?.label ?? "Unknown signature"
        let mime = sig?.mime ?? "unknown"
        let ext = fxExt(file.name)
        lines.append("\(file.name): \(label) (\(mime))")
        let magic = [UInt8](file.data.prefix(16)).map { String(format: "%02x", $0) }.joined(separator: " ")
        rowObjects.append("{\"name\":\(fxJSONEscape(file.name)),\"detected\":\(fxJSONEscape(mime)),\"label\":\(fxJSONEscape(label)),\"extension\":\(fxJSONEscape(ext)),\"extensionMime\":\(fxJSONEscape(fxExtToMime(ext) ?? "unknown")),\"magic\":\(fxJSONEscape(magic))}")
        await progress.report(Double(index + 1) / Double(input.files.count), file.name)
    }
    let text = lines.joined(separator: "\n")
    return ToolOutput(text: text, preview: PreviewPayload.text(text),
                      metadata: ["files": .number(Double(input.files.count)),
                                 "json": .string("[" + rowObjects.joined(separator: ",") + "]")])
}

private func fxSizeAnalyzer(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFolder(input)
    _ = try fxFirstFile(input, message: "Drop a file to inspect.")
    let sorted = input.files.sorted { $0.data.count > $1.data.count }
    let total = input.files.reduce(0) { $0 + $1.data.count }
    let rows = sorted.map { [fxCell($0.name), fxHumanBytes($0.data.count), fxCell(fxDeclaredType($0))] }
    let text = fxTable(["File", "Size", "Type"], rows)
    if progress.isCancelled { throw EngineError.cancelled }
    await progress.report(1, "Done")
    let filesJson = sorted.map { "{\"name\":\(fxJSONEscape($0.name)),\"bytes\":\($0.data.count),\"readable\":\(fxJSONEscape(fxHumanBytes($0.data.count))),\"type\":\(fxJSONEscape(fxDeclaredType($0)))}" }
    return fxOut(text, kind: .table, metadata: [
        "files": .number(Double(sorted.count)),
        "totalBytes": .number(Double(total)),
        "json": .string("{\"files\":[" + filesJson.joined(separator: ",") + "],\"total\":\(total)}"),
    ])
}

private func fxCell(_ value: String) -> String {
    value.replacingOccurrences(of: "|", with: "\\|")
}

private func fxDuplicates(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFolder(input)
    _ = try fxFirstFile(input, message: "Drop a file to inspect.")
    var byHash: [String: [NamedBytes]] = [:]
    var order: [String] = []
    for (index, file) in input.files.enumerated() {
        if progress.isCancelled { throw EngineError.cancelled }
        let hash = fxSHA256(file.data)
        if byHash[hash] == nil { order.append(hash) }
        byHash[hash, default: []].append(file)
        await progress.report(Double(index + 1) / Double(input.files.count), file.name)
    }
    let groups = order.compactMap { hash -> (hash: String, files: [NamedBytes])? in
        guard let group = byHash[hash], group.count > 1 else { return nil }
        return (hash, group)
    }
    let text = groups.isEmpty
        ? "No duplicate files found."
        : groups.map { "\($0.hash): \($0.files.map { $0.name }.joined(separator: ", "))" }.joined(separator: "\n")
    let wasted = groups.reduce(0) { $0 + ($1.files.count - 1) * ($1.files.first?.data.count ?? 0) }
    let groupsJson = groups.map { g in
        let names = g.files.map { fxJSONEscape($0.name) }.joined(separator: ",")
        return "{\"sha256\":\(fxJSONEscape(g.hash)),\"names\":[\(names)],\"bytes\":\(g.files.first?.data.count ?? 0),\"readable\":\(fxJSONEscape(fxHumanBytes(g.files.first?.data.count ?? 0)))}"
    }
    return fxOut(text, metadata: [
        "duplicates": .number(Double(groups.count)),
        "hashed": .number(Double(input.files.count)),
        "wastedBytes": .number(Double(wasted)),
        "json": .string("{\"groups\":[" + groupsJson.joined(separator: ",") + "],\"hashed\":\(input.files.count)}"),
    ])
}

private func fxLines(_ text: String) -> [String] {
    if text.isEmpty { return [] }
    var lines = text.components(separatedBy: "\n")
    if text.hasSuffix("\n") { lines.removeLast() }
    return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
}

/// Line counts from a bounded LCS; falls back to a multiset intersection
/// for inputs too large for the DP table.
private func fxTextDiffCounts(_ a: [String], _ b: [String]) -> (added: Int, removed: Int, common: Int) {
    let product = a.count.multipliedReportingOverflow(by: b.count)
    if !product.overflow, product.partialValue <= 4_000_000, !a.isEmpty, !b.isEmpty {
        var previous = [Int](repeating: 0, count: b.count + 1)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            for j in 1...b.count {
                current[j] = a[i - 1] == b[j - 1] ? previous[j - 1] + 1 : max(previous[j], current[j - 1])
            }
            swap(&previous, &current)
        }
        let common = previous[b.count]
        return (b.count - common, a.count - common, common)
    }
    var counts: [String: Int] = [:]
    for line in a { counts[line, default: 0] += 1 }
    var common = 0
    for line in b {
        if let remaining = counts[line], remaining > 0 {
            counts[line] = remaining - 1
            common += 1
        }
    }
    return (b.count - common, a.count - common, common)
}

private func fxIsTextData(_ data: Data) -> Bool {
    data.count <= FxLimits.maxTextBytes && fxIsTextSample(data)
}

private func fxCompare(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFiles(input)
    guard input.files.count >= 2 else {
        throw fxInvalid(fxSlug(input), "Choose two files to compare.")
    }
    let a = input.files[0].data
    let b = input.files[1].data
    if progress.isCancelled { throw EngineError.cancelled }
    var firstDiff = -1
    let overlap = min(a.count, b.count)
    var index = a.startIndex
    let bStart = b.startIndex
    var offset = 0
    while offset < overlap {
        if a[index] != b[bStart + offset] { firstDiff = offset; break }
        index += 1
        offset += 1
    }
    let identical = a.count == b.count && firstDiff == -1
    let shaA = fxSHA256(a)
    let shaB = fxSHA256(b)
    var text: String
    if identical {
        text = "Identical: both files are \(a.count) bytes."
    } else if firstDiff == -1 {
        text = "Different. First differing byte at offset size mismatch (\(a.count) vs \(b.count))."
    } else {
        text = "Different. First differing byte at offset \(firstDiff)."
    }
    var kind: PreviewKind = .text
    var added = 0
    var removed = 0
    if !identical, fxIsTextData(a), fxIsTextData(b),
       let textA = String(data: a, encoding: .utf8), let textB = String(data: b, encoding: .utf8) {
        let linesA = fxLines(textA)
        let linesB = fxLines(textB)
        let counts = fxTextDiffCounts(linesA, linesB)
        added = counts.added
        removed = counts.removed
        text += "\nText diff: \(linesA.count) vs \(linesB.count) lines, \(added) added, \(removed) removed."
        kind = .diff
    }
    await progress.report(1, "Done")
    return fxOut(text, kind: kind, metadata: [
        "identical": .string(identical ? "yes" : "no"),
        "sizeA": .number(Double(a.count)),
        "sizeB": .number(Double(b.count)),
        "firstDiff": .number(Double(firstDiff)),
        "sha256A": .string(shaA),
        "sha256B": .string(shaB),
        "addedLines": .number(Double(added)),
        "removedLines": .number(Double(removed)),
        "json": .string("{\"identical\":\(identical),\"sizeA\":\(a.count),\"sizeB\":\(b.count),\"firstDiff\":\(firstDiff),\"sha256A\":\(fxJSONEscape(shaA)),\"sha256B\":\(fxJSONEscape(shaB))}"),
    ])
}

private func fxFolderInspector(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFolder(input)
    _ = try fxFirstFile(input, message: "Drop a file to inspect.")
    var byExt: [String: (count: Int, bytes: Int)] = [:]
    let total = input.files.reduce(0) { $0 + $1.data.count }
    for (index, file) in input.files.enumerated() {
        if progress.isCancelled { throw EngineError.cancelled }
        let ext = fxFolderExt(file.name)
        var entry = byExt[ext] ?? (0, 0)
        entry.count += 1
        entry.bytes += file.data.count
        byExt[ext] = entry
        await progress.report(total > 0 ? Double(file.data.count) / Double(max(total, 1)) : Double(index + 1) / Double(input.files.count), file.name)
    }
    let rows = byExt.sorted { $0.value.bytes > $1.value.bytes }
    let text = fxTable(["Extension", "Files", "Bytes", "Readable"],
                        rows.map { [fxCell($0.key), "\($0.value.count)", "\($0.value.bytes)", fxHumanBytes($0.value.bytes)] })
    let byExtJson = rows.map { "\(fxJSONEscape($0.key)):{\"count\":\($0.value.count),\"bytes\":\($0.value.bytes)}" }
    return fxOut(text, kind: .table, metadata: [
        "files": .number(Double(input.files.count)),
        "totalBytes": .number(Double(total)),
        "json": .string("{\"byExt\":{\(byExtJson.joined(separator: ","))},\"total\":\(total),\"count\":\(input.files.count)}"),
    ])
}

private func fxFolderExt(_ name: String) -> String {
    let ext = fxExt(name)
    return ext.isEmpty ? "none" : ext
}

// MARK: - Batch rename

private struct FxRenameRule { var find: String; var replace: String }

private func fxParseRules(_ input: ToolInput) -> [FxRenameRule] {
    if fxOptHas(input, "rules") {
        switch input.options.values["rules"] {
        case .list(let items):
            return items.map { item in
                if let eq = item.firstIndex(of: "=") {
                    return FxRenameRule(find: String(item[..<eq]), replace: String(item[item.index(after: eq)...]))
                }
                return FxRenameRule(find: item, replace: "")
            }
        case .string(let raw) where !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            if let data = raw.data(using: .utf8),
               let parsed = try? JSONSerialization.jsonObject(with: data),
               let array = parsed as? [Any] {
                return array.compactMap { element in
                    guard let dict = element as? [String: Any] else { return nil }
                    return FxRenameRule(find: "\(dict["find"] ?? "")", replace: "\(dict["replace"] ?? "")")
                }
            }
            if let value = input.options.values["rules"]?.stringValue {
                return [FxRenameRule(find: value, replace: "")]
            }
            return []
        default:
            break
        }
    }
    if fxOptHas(input, "find") {
        return [FxRenameRule(find: input.options.string("find"), replace: input.options.string("replace"))]
    }
    return []
}

private func fxTitleCase(_ value: String) -> String {
    // Mirrors the web /\b\w/g uppercase transform (ASCII word characters).
    var result = ""
    var wordBoundary = true
    for character in value {
        let isWord = character.isASCII && (character.isLetter || character.isNumber || character == "_")
        if wordBoundary && isWord {
            result += character.uppercased()
        } else {
            result.append(character)
        }
        wordBoundary = !isWord
    }
    return result
}

private func fxBatchRename(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFiles(input)
    guard !input.files.isEmpty else {
        throw fxInvalid(fxSlug(input), "Choose files to rename.")
    }
    let prefix = input.options.string("prefix")
    let suffix = input.options.string("suffix")
    let start = max(0, fxOptInt(input, "start", 1) == 0 ? 1 : fxOptInt(input, "start", 1))
    let padding = min(10, max(1, fxOptInt(input, "padding", 2) == 0 ? 2 : fxOptInt(input, "padding", 2)))
    let caseMode = input.options.string("caseMode", default: "keep")
    let rules = fxParseRules(input)
    let keepExt = fxOptBool(input, "keepExtension", true)
    let numberPosition = fxOptHas(input, "numberPosition") ? input.options.string("numberPosition") : "after"

    var mapping: [(from: String, to: String)] = []
    var renamed: [NamedBytes] = []
    for (index, file) in input.files.enumerated() {
        if progress.isCancelled { throw EngineError.cancelled }
        var base = file.name
        let ext: String
        if base.contains("."), let dot = base.lastIndex(of: ".") {
            ext = String(base[dot...])
        } else {
            ext = ""
        }
        if keepExt && !ext.isEmpty { base = String(base.dropLast(ext.count)) }
        for rule in rules where !rule.find.isEmpty {
            base = base.replacingOccurrences(of: rule.find, with: rule.replace)
        }
        if !prefix.isEmpty { base = prefix + base }
        if !suffix.isEmpty { base = base + suffix }
        if numberPosition != "none" {
            var number = String(start + index)
            while number.count < padding { number = "0" + number }
            base = numberPosition == "before" ? "\(number)-\(base)" : "\(base)-\(number)"
        }
        switch caseMode {
        case "lower": base = base.lowercased()
        case "upper": base = base.uppercased()
        case "title": base = fxTitleCase(base)
        default: break
        }
        let sanitized = base.map { "/\\:*?\"<>|".contains($0) ? "_" : $0 }.reduce(into: "") { $0.append($1) }
        let finalBase = sanitized.isEmpty ? "renamed" : sanitized
        mapping.append((file.name, finalBase + (keepExt ? ext : "")))
        renamed.append(NamedBytes(name: finalBase + (keepExt ? ext : ""), data: file.data, typeIdentifier: file.typeIdentifier))
        await progress.report(Double(index + 1) / Double(input.files.count) * 0.8, file.name)
    }
    // De-duplicate colliding output names; the plan text shows final names.
    let deduped = fxDedupNames(renamed.map { $0.name })
    let finalFiles = zip(renamed, deduped).map { NamedBytes(name: $1, data: $0.data, typeIdentifier: $0.typeIdentifier) }
    let plan = zip(mapping, deduped).map { "\($0.from) → \($1)" }.joined(separator: "\n")
    await progress.report(1, "Renamed")
    return ToolOutput(text: plan, preview: PreviewPayload.text(plan), files: finalFiles,
                      metadata: ["files": .number(Double(finalFiles.count))])
}

// MARK: - Engine dispatch

public struct FxFileInspectorEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        switch fxMode(input) {
        case "file-type-detector": return try await fxTypeDetector(input, progress)
        case "file-size-analyzer": return try await fxSizeAnalyzer(input, progress)
        case "duplicate-files": return try await fxDuplicates(input, progress)
        case "file-compare": return try await fxCompare(input, progress)
        case "folder-inspector": return try await fxFolderInspector(input, progress)
        case "hex-viewer":
            // Not an owned files slug; still honest via inspector output.
            return try await fxInspector(input, progress)
        default: return try await fxInspector(input, progress)
        }
    }
}

public struct FxBatchRenameEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try await fxBatchRename(input, progress)
    }
}
