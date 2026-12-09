import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct ToolEditor: View {
    let tool: LocalTool
    @State private var input = ""
    @State private var output: String?
    @State private var error: String?
    @State private var ticket = UUID()
    @State private var busy = false
    @State private var importing = false
    @State private var exporting = false
    @State private var copied = false
    @FocusState private var editingInput: Bool
    @State private var decode = false
    @State private var dataURL = false
    @State private var fullURI = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Runs on this device. Text and files are not uploaded.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Label("Input", systemImage: "text.alignleft").font(.headline)
                TextEditor(text: $input)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .focused($editingInput)
                    .accessibilityLabel("Input text")
                    .accessibilityIdentifier("inputText")
                    .frame(minHeight: 120)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.4)))
                Button("Open UTF-8 File…") { importing = true }.disabled(busy)
                if tool == .base64 {
                    Toggle("Decode instead of encode", isOn: $decode)
                    if !decode { Toggle("Include data URL prefix", isOn: $dataURL) }
                }
                if tool == .urlEncode || tool == .urlDecode {
                    Toggle("Use full URI mode", isOn: $fullURI)
                }
                Button("Run", action: run)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                    .disabled(busy).accessibilityIdentifier("runTool")
                if busy { ProgressView("Working…") }
                if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.primary) }
                if let output {
                    Text("Result").font(.headline)
                    Text(verbatim: output.isEmpty ? "(Empty result)" : output)
                        .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        .accessibilityIdentifier("toolResult")
                    ViewThatFits(in: .horizontal) {
                        HStack { resultActions(output) }
                        VStack(alignment: .leading) { resultActions(output) }
                    }
                    if copied { Label("Copied", systemImage: "checkmark") }
                }
            }.padding().frame(maxWidth: 840, alignment: .leading).frame(maxWidth: .infinity)
        }
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editingInput = false }
            }
        }
        #endif
        .navigationTitle(tool.title)
        .onChange(of: input) { _ in invalidate() }
        .onChange(of: decode) { _ in invalidate() }
        .onChange(of: dataURL) { _ in invalidate() }
        .onChange(of: fullURI) { _ in invalidate() }
        .onDisappear { invalidate() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text, .data]) { result in
            switch result {
            case .success(let url): readFile(url)
            case .failure(let cause): if !isCancellation(cause) { error = cause.localizedDescription }
            }
        }
        .fileExporter(isPresented: $exporting, document: OutputFile(text: output ?? ""), contentType: .plainText,
                      defaultFilename: tool.rawValue + "-result.txt") { result in
            if case .failure(let cause) = result, !isCancellation(cause) { error = cause.localizedDescription }
        }
    }

    @ViewBuilder
    private func resultActions(_ value: String) -> some View {
        Button("Copy") {
            #if os(macOS)
            let board = NSPasteboard.general
            board.clearContents()
            copied = board.setString(value, forType: .string)
            #else
            UIPasteboard.general.string = value
            copied = true
            #endif
        }
        Button("Save as Text…") { exporting = true }
        ShareLink(item: value)
    }

    private func isCancellation(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError
    }
    private func invalidate() {
        ticket = UUID(); busy = false; output = nil; error = nil; copied = false
    }
    private func run() {
        editingInput = false
        invalidate()
        let id = ticket, source = input, selected = tool, dec = decode, prefix = dataURL, uri = fullURI
        busy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try selected.run(source, decode: dec, dataURL: prefix, fullURI: uri) }
            }.value
            guard ticket == id else { return }
            busy = false
            switch result {
            case .success(let text): output = text
            case .failure(let cause): error = cause.localizedDescription
            }
        }
    }
    private func readFile(_ url: URL) {
        invalidate()
        let id = ticket
        busy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { () throws -> String in
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    // A bounded read, even when a provider supplies misleading size metadata.
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    var data = Data()
                    while data.count <= LocalTool.limit {
                        guard let chunk = try handle.read(upToCount: min(65536, LocalTool.limit + 1 - data.count)), !chunk.isEmpty else { break }
                        data.append(chunk)
                    }
                    guard data.count <= LocalTool.limit else { throw LocalTool.Problem.tooLarge }
                    guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
                    return text
                }
            }.value
            guard ticket == id else { return }
            busy = false
            switch result {
            case .success(let text): input = text
            case .failure(let cause): error = cause.localizedDescription
            }
        }
    }
}

private struct OutputFile: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    let text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let value = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        text = value
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
