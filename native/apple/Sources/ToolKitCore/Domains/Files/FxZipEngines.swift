import Foundation

// zip-tool family: create / browse / extract, selected by the tab option.
// Text/table formats match src/features/files/zip-tool.ts, with the entry
// compression method added to the browse table as the package spec requires.

private func fxZipTab(_ input: ToolInput) -> String {
    if fxOptHas(input, "tab") {
        let tab = input.options.string("tab")
        if !tab.isEmpty { return tab }
    }
    switch input.slug {
    case "zip-create": return "create"
    case "zip-browser": return "browse"
    default: return "extract"
    }
}

private func fxZipCompress(_ input: ToolInput) -> (compress: Bool, label: String) {
    let value = fxOptHas(input, "compression") ? input.options.string("compression") : "balanced"
    return (value != "store", value.isEmpty ? "balanced" : value)
}

private func fxZipTable(_ entries: [FxZipEntryInfo]) -> String {
    var lines = ["| Entry | Size | Compression |", "| --- | --- | --- |"]
    for entry in entries {
        lines.append("| \(entry.name) | \(fxHumanBytes(entry.uncompressedSize)) | \(entry.methodLabel) |")
    }
    return lines.joined(separator: "\n")
}

private func fxZipRowsJSON(_ entries: [FxZipEntryInfo]) -> String {
    let rows = entries.map {
        "{\"name\":\(fxJSONEscape($0.name)),\"bytes\":\($0.uncompressedSize),\"compressed\":\($0.compressedSize),\"readable\":\(fxJSONEscape(fxHumanBytes($0.uncompressedSize))),\"compression\":\(fxJSONEscape($0.methodLabel.lowercased()))}"
    }
    return "[" + rows.joined(separator: ",") + "]"
}

private func fxZipCreate(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFiles(input)
    guard !input.files.isEmpty else {
        throw fxInvalid(input.slug, "Add files to the archive.")
    }
    let (compress, label) = fxZipCompress(input)
    var archiveName = fxOptHas(input, "archiveName") ? input.options.string("archiveName") : "archive.zip"
    archiveName = fxBaseName(archiveName.trimmingCharacters(in: .whitespaces))
    if archiveName.lowercased().hasSuffix(".zip") {
        archiveName = String(archiveName.dropLast(4))
    }
    if archiveName.isEmpty { archiveName = "archive" }
    archiveName += ".zip"
    for (index, file) in input.files.enumerated() {
        if progress.isCancelled { throw EngineError.cancelled }
        await progress.report(Double(index + 1) / Double(input.files.count) * 0.5, file.name)
    }
    let entries = input.files.map { (name: $0.name, data: $0.data) }
    let zipData = try FxZip.write(entries: entries, compress: compress, slug: input.slug)
    await progress.report(1, "ZIP ready")
    let infos = try FxZip.listEntries(zipData, slug: input.slug)
    let table = fxZipTable(infos)
    return ToolOutput(
        text: table,
        preview: PreviewPayload(kind: .table, text: table, caption: "Archive contents"),
        files: [NamedBytes(name: archiveName, data: zipData, typeIdentifier: "public.zip")],
        metadata: [
            "entries": .number(Double(entries.count)),
            "bytes": .number(Double(zipData.count)),
            "compression": .string(label),
            "json": .string(fxZipRowsJSON(infos)),
        ],
        notice: "Folder paths are preserved when the folder is dropped with its relative paths.")
}

private func fxZipChosenNames(_ input: ToolInput) -> [String]? {
    for key in ["entry", "entryName", "extract", "file"] {
        if fxOptHas(input, key) {
            let value = input.options.string(key).trimmingCharacters(in: .whitespaces)
            if !value.isEmpty { return [value] }
        }
    }
    if fxOptHas(input, "selected") {
        let list = input.options.list("selected")
        if !list.isEmpty { return list }
        let value = input.options.string("selected").trimmingCharacters(in: .whitespaces)
        if !value.isEmpty {
            // Accept comma-separated names as well as a single name.
            let parts = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return parts.isEmpty ? [value] : parts
        }
    }
    return nil
}

private func fxZipExtract(_ input: ToolInput, entries: [FxZipEntryInfo], archive: Data, progress: ProgressSink) async throws -> ToolOutput {
    var chosen = entries
    if let names = fxZipChosenNames(input) {
        let wanted = Set(names)
        chosen = entries.filter { wanted.contains($0.name) || wanted.contains(fxBaseName($0.name)) }
        if chosen.isEmpty {
            // Fall back to a single index option.
            let index = fxOptInt(input, "entryIndex", -1)
            if entries.indices.contains(index) { chosen = [entries[index]] }
        }
    } else {
        let index = fxOptInt(input, "entryIndex", -1)
        if entries.indices.contains(index) { chosen = [entries[index]] }
    }
    guard !chosen.isEmpty else {
        throw fxInvalid(input.slug, "No files were selected for extraction.")
    }
    if progress.isCancelled { throw EngineError.cancelled }
    let table = fxZipTable(entries)
    let extracted = try FxZip.extractAll(chosen, from: archive, slug: input.slug)
    await progress.report(1, "Extracted")
    if extracted.count == 1, let only = extracted.first {
        let base = fxBaseName(only.name)
        return ToolOutput(
            text: table,
            preview: PreviewPayload(kind: .table, text: table, caption: "Archive contents"),
            files: [NamedBytes(name: base.isEmpty ? only.name : base, data: only.data, typeIdentifier: fxGuessMime(only.name))],
            metadata: ["entries": .number(1), "json": .string(fxZipRowsJSON(entries))])
    }
    let zipData = try FxZip.write(entries: extracted.map { (name: $0.name, data: $0.data) }, compress: false, slug: input.slug)
    return ToolOutput(
        text: table,
        preview: PreviewPayload(kind: .table, text: table, caption: "Archive contents"),
        files: [NamedBytes(name: "extracted.zip", data: zipData, typeIdentifier: "public.zip")],
        metadata: [
            "entries": .number(Double(extracted.count)),
            "bytes": .number(Double(zipData.count)),
            "json": .string(fxZipRowsJSON(entries)),
        ])
}

private func fxZipRun(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try fxCheckFiles(input)
    var tab = fxZipTab(input)
    // zip-browser extracts when the caller names an entry to extract.
    if input.slug == "zip-browser", tab == "browse", fxZipChosenNames(input) != nil {
        tab = "extract"
    }
    if tab == "create" {
        return try await fxZipCreate(input, progress)
    }
    guard let archiveFile = input.files.first else {
        throw fxInvalid(input.slug, "Choose a ZIP file.")
    }
    let archive = archiveFile.data
    guard FxZip.isZip(archive) else {
        throw fxInvalid(input.slug, "This archive could not be opened.")
    }
    let all = try FxZip.listEntries(archive, slug: input.slug)
    let entries = all.filter { !$0.isDirectory }
    if progress.isCancelled { throw EngineError.cancelled }
    await progress.report(0.5, archiveFile.name)
    if tab == "browse" {
        let table = fxZipTable(entries)
        // An archive with no file entries still returns its (header-only) table.
        return ToolOutput(
            text: table,
            preview: PreviewPayload(kind: .table, text: table, caption: "Archive contents"),
            metadata: [
                "entries": .number(Double(entries.count)),
                "bytes": .number(Double(archive.count)),
                "json": .string(fxZipRowsJSON(entries)),
            ])
    }
    if tab == "extract" {
        return try await fxZipExtract(input, entries: entries, archive: archive, progress: progress)
    }
    throw fxInvalid(input.slug, "Choose a ZIP mode: create, browse, or extract.")
}

public struct FxZipToolEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try await fxZipRun(input, progress)
    }
}
