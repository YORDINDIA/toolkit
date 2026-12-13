import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif
#if canImport(PDFKit)
import PDFKit
#endif

struct ToolScreen: View {
    let spec: ToolSpec
    @EnvironmentObject var model: AppModel
    @State private var input = ""
    @State private var optionValues: [String: OptionValue] = [:]
    @State private var output: ToolOutput?
    @State private var errorText: String?
    @State private var busy = false
    @State private var progress: Double = 0
    @State private var importing = false
    @State private var exporting = false
    @State private var copied = false
    @State private var shareURL: URL?
    @State private var runTask: Task<Void, Never>?
    @FocusState private var editingInput: Bool

    private var inputBinding: Binding<String> {
        Binding(get: { input }, set: { input = $0; invalidateResult() })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                inputSection
                optionsSection
                actionBar
                statusSection()
                if let output {
                    resultSection(output)
                }
            }
            .padding()
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(spec.name)
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editingInput = false }
            }
        }
        #endif
        .onAppear {
            if optionValues.isEmpty {
                optionValues = spec.optionBag().values
            }
        }
        .onDisappear { invalidateResult() }
        .fileImporter(isPresented: $importing, allowedContentTypes: allowedTypes, allowsMultipleSelection: spec.input == .files || spec.input == .folder) { result in
            handleImport(result)
        }
        .fileExporter(isPresented: $exporting, document: exportDocument, contentType: exportType, defaultFilename: exportName) { result in
            if case .failure(let e) = result, !isCancellation(e) {
                errorText = e.localizedDescription
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(spec.description).font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Label("Runs on this device", systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(model.isFavorite(spec.id) ? "Favorited" : "Favorite") {
                    model.toggleFavorite(spec.id)
                }
                .accessibilityIdentifier("tool.favorite")
            }
            if !EngineRegistry.isSupported(slug: spec.id) {
                Label("Native engine pending. This tool is listed so its status stays honest.", systemImage: "wrench")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var inputSection: some View {
        Text("Input").font(.headline)
        switch spec.input {
        case .text:
            TextEditor(text: inputBinding)
                .font(.system(.body, design: .monospaced))
                .autocorrectionDisabled()
                .focused($editingInput)
                .accessibilityLabel("Input text")
                .accessibilityIdentifier("inputText")
                .frame(minHeight: 120)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.4)))
            HStack {
                Button("Open Text File…") { importing = true }.disabled(busy)
                Spacer()
                Text("\(input.utf8.count) bytes").font(.caption).foregroundStyle(.secondary)
            }
        case .file, .files:
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(importedFiles.enumerated()), id: \.offset) { idx, f in
                    HStack {
                        Image(systemName: "doc").foregroundStyle(.secondary)
                        Text(f.name).lineLimit(1)
                        Spacer()
                        Text(byteText(f.data.count)).font(.caption).foregroundStyle(.secondary)
                        Button("Remove") { removeFile(at: idx) }
                    }
                }
                Button(spec.input == .files ? "Add Files…" : "Choose File…") { importing = true }
                    .disabled(busy)
                    .accessibilityIdentifier("input.file")
                if importedFiles.isEmpty {
                    Text("No file selected. Files stay on this device.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        case .folder:
            VStack(alignment: .leading, spacing: 8) {
                ForEach(importedFiles.prefix(20), id: \.name) { f in
                    Label(f.name, systemImage: "doc").font(.subheadline).lineLimit(1)
                }
                if importedFiles.count > 20 {
                    Text("…and \(importedFiles.count - 20) more").font(.caption).foregroundStyle(.secondary)
                }
                Button("Choose Folder…") { importing = true }.disabled(busy)
                if importedFiles.isEmpty {
                    Text("No folder selected. Scanning happens only in the folder you pick.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        case .camera:
            Label("Camera opens on tap in the capture surface. Permission is asked only when you start.", systemImage: "camera")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Choose Photo File…") { importing = true }.disabled(busy)
        case .microphone:
            Label("Microphone recording starts only on tap. Denied permission shows how to allow it.", systemImage: "mic")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Choose Audio File…") { importing = true }.disabled(busy)
        case .screen:
            Label("Screen recording shows a visible stop control. This app records its own screen only.", systemImage: "record.circle")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Choose Video File…") { importing = true }.disabled(busy)
        case .none:
            Text("No input needed. Run the tool to produce a result.").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @State private var importedFiles: [NamedBytes] = []

    @ViewBuilder
    private var optionsSection: some View {
        let opts = spec.options ?? []
        if !opts.isEmpty {
            Text("Options").font(.headline)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(opts) { opt in
                    if isShown(opt) {
                        OptionField(opt: opt, value: binding(for: opt.key)) { v in
                            optionValues[opt.key] = v
                            invalidateResult()
                        }
                    }
                }
            }
        }
    }

    private func isShown(_ opt: OptionSpec) -> Bool {
        guard let sw = opt.showWhen else { return true }
        let current = optionValues[sw.key]?.stringValue ?? ""
        return current == sw.equals.stringValue
    }

    private func binding(for key: String) -> OptionValue? {
        optionValues[key]
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button("Run", action: run)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(busy)
                .accessibilityIdentifier("runTool")
            if busy {
                Button("Cancel") { cancelRun() }
                ProgressView(value: progress)
            }
            Button("Reset") { resetAll() }.disabled(busy)
        }
    }

    @ViewBuilder
    private func statusSection() -> some View {
        if let errorText {
            Label(errorText, systemImage: "exclamationmark.circle")
                .foregroundStyle(.primary)
                .accessibilityIdentifier("tool.error")
        }
        if busy {
            Text("Working on this device…").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func resultSection(_ out: ToolOutput) -> some View {
        Text("Result").font(.headline)
        previewView(out)
        if !out.metadata.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(out.metadata.keys.sorted().prefix(8)), id: \.self) { k in
                    HStack(alignment: .top) {
                        Text(k).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(metadataText(out.metadata[k])).font(.caption.monospaced()).multilineTextAlignment(.trailing)
                    }
                }
            }
            .accessibilityIdentifier("tool.metadata")
        }
        if let notice = out.notice {
            Text(notice).font(.subheadline).foregroundStyle(.secondary)
        }
        ViewThatFits(in: .horizontal) {
            HStack { resultActions(out) }
            VStack(alignment: .leading) { resultActions(out) }
        }
        if copied { Label("Copied", systemImage: "checkmark") }
    }

    @ViewBuilder
    private func previewView(_ out: ToolOutput) -> some View {
        switch spec.preview {
        case .image:
            if let data = out.preview?.data ?? out.files.first?.data {
                PlatformImageView(data: data)
                    .accessibilityIdentifier("preview.image")
            } else {
                Text("Result image is in the output file.").foregroundStyle(.secondary)
            }
        case .pdf:
            if let data = out.preview?.data ?? out.files.first?.data, let doc = PDFDocument(data: data) {
                PDFPreviewView(data: data)
                    .frame(minHeight: 320)
                    .accessibilityIdentifier("preview.pdf")
                Text("\(doc.pageCount) pages").font(.caption).foregroundStyle(.secondary)
            } else {
                Text(out.text ?? "PDF result is in the output file.").foregroundStyle(.secondary)
            }
        case .audio:
            Label(out.files.first?.name ?? "Audio result ready to save or share.", systemImage: "waveform")
                .accessibilityIdentifier("preview.audio")
        case .video:
            Label(out.files.first?.name ?? "Video result ready to save or share.", systemImage: "film")
                .accessibilityIdentifier("preview.video")
        case .none:
            Label("Complete. Use Copy, Share, or Save.", systemImage: "checkmark.circle")
                .accessibilityIdentifier("preview.none")
        default:
            let bodyText = out.text ?? out.preview?.text ?? out.preview?.html ?? ""
            if bodyText.isEmpty, !out.files.isEmpty {
                Text("Output file ready: \(out.files.map(\.name).joined(separator: ", "))")
                    .foregroundStyle(.secondary)
            } else {
                Text(verbatim: bodyText.isEmpty ? "(Empty result)" : bodyText)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .accessibilityIdentifier(spec.preview == .table ? "preview.table" : (spec.preview == .diff ? "preview.diff" : "toolResult"))
                if spec.preview == .html {
                    Text("Preview shows text only. Styles and scripts are not applied.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func resultActions(_ out: ToolOutput) -> some View {
        if let t = out.text, !t.isEmpty {
            Button("Copy") { copyText(t) }
        }
        if let shareURL {
            ShareLink(item: shareURL) { Text("Share") }
        }
        if out.text != nil || !out.files.isEmpty {
            Button("Save…") { exporting = true }
        }
    }

    // MARK: - Export helpers

    private var exportDocument: BytesDocument {
        if let f = output?.files.first {
            return BytesDocument(data: f.data)
        }
        return BytesDocument(data: Data((output?.text ?? "").utf8))
    }

    private var exportType: UTType {
        if let name = output?.files.first?.name, let t = UTType(filenameExtension: (name as NSString).pathExtension) {
            return t
        }
        if let first = spec.exports.first, let t = UTType(filenameExtension: first) { return t }
        return .plainText
    }

    private var exportName: String {
        output?.files.first?.name ?? "\(spec.id)-result.txt"
    }

    // MARK: - Actions

    private func invalidateResult() {
        output = nil
        errorText = nil
        copied = false
        shareURL = nil
        progress = 0
    }

    private func resetAll() {
        input = ""
        importedFiles = []
        optionValues = spec.optionBag().values
        invalidateResult()
    }

    private func cancelRun() {
        runTask?.cancel()
        busy = false
        errorText = "Cancelled."
    }

    private func run() {
        editingInput = false
        if spec.input == .text, input.utf8.count > 10 * 1024 * 1024 {
            errorText = "Choose text no larger than 10 MiB."
            return
        }
        errorText = nil
        output = nil
        copied = false
        busy = true
        progress = 0
        let specCopy = spec
        let textCopy = spec.input == .text ? input : (input.isEmpty ? nil : input)
        let filesCopy = importedFiles
        let opts = OptionBag(values: optionValues)
        let sink = CallbackProgressSink { frac, _ in
            Task { @MainActor in progress = frac }
        }
        runTask = Task {
            do {
                let out = try await Task.detached(priority: .userInitiated) {
                    try await EngineRegistry.run(spec: specCopy, text: textCopy, files: filesCopy, userValues: opts.values, progress: sink)
                }.value
                guard !Task.isCancelled else { return }
                busy = false
                output = out
                prepareShare(out)
                model.recordRecent(spec.id)
            } catch let e as EngineError {
                guard !Task.isCancelled else { return }
                busy = false
                errorText = e.errorDescription ?? "The tool could not finish."
            } catch {
                guard !Task.isCancelled else { return }
                busy = false
                errorText = error.localizedDescription
            }
        }
    }

    private func prepareShare(_ out: ToolOutput) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ToolKitShare", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let f = out.files.first {
            let url = dir.appendingPathComponent(f.name)
            try? f.data.write(to: url)
            shareURL = url
        } else if let t = out.text {
            let url = dir.appendingPathComponent("\(spec.id)-result.txt")
            try? Data(t.utf8).write(to: url)
            shareURL = url
        }
    }

    private func copyText(_ t: String) {
        #if os(macOS)
        let board = NSPasteboard.general
        board.clearContents()
        copied = board.setString(t, forType: .string)
        #else
        UIPasteboard.general.string = t
        copied = true
        #endif
    }

    private func removeFile(at idx: Int) {
        guard importedFiles.indices.contains(idx) else { return }
        importedFiles.remove(at: idx)
        invalidateResult()
    }

    private var allowedTypes: [UTType] {
        if spec.input == .folder { return [.folder] }
        var types: [UTType] = []
        for a in spec.accepts ?? [] {
            switch a {
            case "image/*": types.append(.image)
            case "application/pdf": types.append(.pdf)
            case "audio/*": types.append(.audio)
            case "video/*": types.append(.movie)
            case "*/*": types.append(.data)
            default:
                if let t = UTType(filenameExtension: a.trimmingCharacters(in: CharacterSet(charactersIn: "."))) {
                    types.append(t)
                }
            }
        }
        return types.isEmpty ? [.data] : types
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let e):
            if !isCancellation(e) { errorText = e.localizedDescription }
        case .success(let urls):
            if urls.isEmpty { return }
            let isFolder = spec.input == .folder
            Task {
                let bytes = await Task.detached(priority: .userInitiated) { () -> [NamedBytes] in
                    var out: [NamedBytes] = []
                    if isFolder {
                        for base in urls {
                            let granted = base.startAccessingSecurityScopedResource()
                            defer { if granted { base.stopAccessingSecurityScopedResource() } }
                            if let en = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isRegularFileKey]) {
                                for case let u as URL in en {
                                    guard out.count < 1000 else { break }
                                    guard (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                                    if let d = try? Data(contentsOf: u), d.count <= 250 * 1024 * 1024 {
                                        out.append(NamedBytes(name: u.lastPathComponent, data: d))
                                    }
                                }
                            }
                        }
                    } else {
                        for u in urls {
                            let granted = u.startAccessingSecurityScopedResource()
                            defer { if granted { u.stopAccessingSecurityScopedResource() } }
                            if let d = try? Data(contentsOf: u) {
                                out.append(NamedBytes(name: u.lastPathComponent, data: d, typeIdentifier: (try? u.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.identifier))
                            }
                        }
                    }
                    return out
                }.value
                if spec.input == .folder || spec.input == .files {
                    importedFiles.append(contentsOf: bytes)
                } else {
                    importedFiles = Array(bytes.prefix(1))
                }
                invalidateResult()
            }
        }
    }

    private func isCancellation(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == NSCocoaErrorDomain && e.code == NSUserCancelledError
    }

    private func byteText(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }

    private func metadataText(_ v: MetadataValue?) -> String {
        switch v {
        case .string(let s): return s
        case .number(let d): return d.truncatingRemainder(dividingBy: 1) == 0 ? String(Int64(d)) : String(d)
        case .bool(let b): return b ? "true" : "false"
        case nil: return ""
        }
    }
}

private struct OptionField: View {
    let opt: OptionSpec
    let value: OptionValue?
    let onChange: (OptionValue) -> Void
    @State private var text: String = ""
    @State private var flag: Bool = false
    @State private var number: Double = 0
    @State private var chosen: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(opt.label).font(.subheadline)
            field
                .accessibilityIdentifier("option." + opt.key)
                .accessibilityLabel(opt.label)
            if let help = opt.help, !help.isEmpty {
                Text(help).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { seed() }
    }

    private func seed() {
        text = value?.stringValue ?? opt.placeholder ?? ""
        flag = value?.boolValue ?? false
        number = value?.doubleValue ?? opt.min ?? 0
        chosen = value?.stringValue ?? opt.default?.stringValue ?? ""
    }

    @ViewBuilder
    private var field: some View {
        switch opt.type {
        case "boolean":
            Toggle(opt.label, isOn: Binding(get: { flag }, set: { flag = $0; onChange(.bool($0)) }))
        case "select":
            let choices = opt.options ?? []
            if choices.count <= 5 {
                Picker(opt.label, selection: Binding(get: { chosen }, set: { chosen = $0; onChange(.string($0)) })) {
                    ForEach(choices, id: \.value) { c in Text(c.label).tag(c.value) }
                }
                .pickerStyle(.segmented)
            } else {
                Picker(opt.label, selection: Binding(get: { chosen }, set: { chosen = $0; onChange(.string($0)) })) {
                    ForEach(choices, id: \.value) { c in Text(c.label).tag(c.value) }
                }
                .pickerStyle(.menu)
            }
        case "range":
            HStack {
                Slider(value: Binding(get: { number }, set: { number = $0; onChange(.number($0)) }), in: (opt.min ?? 0)...(opt.max ?? 100))
                TextField(opt.label, value: Binding(get: { number }, set: { number = $0; onChange(.number($0)) }), format: .number)
                    .frame(width: 80).autocorrectionDisabled()
            }
        case "number":
            TextField(opt.placeholder ?? opt.label, value: Binding(get: { number }, set: { number = $0; onChange(.number($0)) }), format: .number)
                .autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
        case "color":
            HStack {
                ColorPicker(opt.label, selection: Binding(get: { Color(hex: text) ?? .primary }, set: { text = $0.hexString; onChange(.string($0.hexString)) }), supportsOpacity: false)
                TextField("#000000", text: Binding(get: { text }, set: { text = $0; onChange(.string($0)) }))
                    .autocorrectionDisabled()
            }
            .labelsHidden()
        case "password":
            SecureField(opt.placeholder ?? opt.label, text: Binding(get: { text }, set: { text = $0; onChange(.string($0)) }))
                .autocorrectionDisabled()
        case "textarea":
            TextEditor(text: Binding(get: { text }, set: { text = $0; onChange(.string($0)) }))
                .frame(minHeight: 72)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.4)))
        default:
            TextField(opt.placeholder ?? opt.label, text: Binding(get: { text }, set: { text = $0; onChange(.string($0)) }))
                .autocorrectionDisabled()
        }
    }
}

extension Color {
    init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    var hexString: String {
        #if os(macOS)
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int(round(c.redComponent * 255)), g = Int(round(c.greenComponent * 255)), b = Int(round(c.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
        #else
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
        #endif
    }
}

#if os(macOS)
import AppKit
private struct PlatformImageView: View {
    let data: Data
    var body: some View {
        if let img = NSImage(data: data) {
            Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 360)
        } else {
            Text("Image result is in the output file.").foregroundStyle(.secondary)
        }
    }
}
#else
private struct PlatformImageView: View {
    let data: Data
    var body: some View {
        if let img = UIImage(data: data) {
            Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 360)
        } else {
            Text("Image result is in the output file.").foregroundStyle(.secondary)
        }
    }
}
#endif

#if canImport(PDFKit)
#if os(macOS)
private struct PDFPreviewView: NSViewRepresentable {
    let data: Data
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.document = PDFDocument(data: data)
        v.autoScales = true
        return v
    }
    func updateNSView(_ nsView: PDFView, context: Context) {}
}
#else
private struct PDFPreviewView: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.document = PDFDocument(data: data)
        v.autoScales = true
        return v
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}
#endif
#endif

private struct BytesDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
