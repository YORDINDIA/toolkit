import SwiftUI
import UniformTypeIdentifiers
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// The tool workspace: input, options, a sticky run bar, and a result card
/// that previews every output file.
struct ToolScreen: View {
    let spec: ToolSpec

    @EnvironmentObject private var model: AppModel
    @State private var input = ""
    @State private var optionValues: [String: OptionValue] = [:]
    @State private var importedFiles: [NamedBytes] = []
    @State private var output: ToolOutput?
    @State private var errorText: String?
    @State private var busy = false
    @State private var progress: Double = 0
    @State private var progressLabel: String?
    @State private var importing = false
    @State private var exporting = false
    @State private var saveTarget: SaveTarget = .text
    @State private var copied = false
    @State private var runTask: Task<Void, Never>?
    @State private var cancellation: CancellationFlag?
    @State private var shareURLs: [URL] = []
    @State private var captureKind: CaptureKind?
    @State private var pendingAutoRun = false
    @FocusState private var editingInput: Bool

    private enum SaveTarget: Equatable {
        case text
        case file(Int)
    }

    private var unsupportedReason: String? {
        EngineRegistry.unsupportedReason(for: spec.id)
    }

    private var inputBinding: Binding<String> {
        Binding(
            get: { input },
            set: {
                input = $0
                invalidateResult()
            }
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let unsupportedReason {
                        unsupportedCard(unsupportedReason)
                    }
                    inputCard
                    optionsCard
                    if let errorText {
                        ErrorBanner(message: errorText)
                            .accessibilityIdentifier("tool.error")
                    }
                    if let output {
                        resultCard(output)
                            .id("result")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(TKTheme.background)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: output != nil) { hasResult in
                guard hasResult else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo("result", anchor: .top)
                }
            }
        }
        .navigationTitle(spec.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.toggleFavorite(spec.id)
                    TKHaptic.tap()
                } label: {
                    Image(systemName: model.isFavorite(spec.id) ? "star.fill" : "star")
                        .foregroundStyle(model.isFavorite(spec.id) ? TKTheme.accentInk : TKTheme.mutedForeground)
                }
                .accessibilityLabel(model.isFavorite(spec.id) ? "Remove from favorites" : "Add to favorites")
                .accessibilityIdentifier("tool.favorite")
            }
            #if os(iOS)
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editingInput = false }
            }
            #endif
        }
        .safeAreaInset(edge: .bottom) { actionBar }
        .onAppear {
            if optionValues.isEmpty { optionValues = defaultOptionValues }
        }
        .onDisappear {
            runTask?.cancel()
            cancellation?.cancel()
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: allowedTypes,
            allowsMultipleSelection: spec.input == .files || spec.input == .folder
        ) { result in
            handleImport(result)
        }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: exportType,
            defaultFilename: exportName
        ) { result in
            if case .failure(let error) = result, !isCancellation(error) {
                errorText = error.localizedDescription
            }
        }
        .sheet(item: $captureKind) { kind in
            CaptureSheet(
                kind: kind,
                onComplete: { applyCapture($0) },
                onClose: { captureKind = nil }
            )
        }
        .onChange(of: captureKind) { value in
            if value == nil, pendingAutoRun {
                pendingAutoRun = false
                run()
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ToolIconView(slug: spec.id, category: spec.category, size: 56)
            VStack(alignment: .leading, spacing: 5) {
                Text(spec.description)
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    LocalBadge()
                    Text(model.categoryLabel(spec.category))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TKCategory.style(spec.category).accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(TKCategory.style(spec.category).tint)
                        .clipShape(Capsule())
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func unsupportedCard(_ reason: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wrench.and.screwdriver.fill")
                .foregroundStyle(TKTheme.warning)
            VStack(alignment: .leading, spacing: 4) {
                Text("Not available in this build")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TKTheme.warningInk)
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(TKTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(TKTheme.warningSoft)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityIdentifier("tool.unsupported")
    }

    // MARK: Input

    @ViewBuilder
    private var inputCard: some View {
        SectionCard(title: "Input") {
            switch spec.input {
            case .text:
                textInput
            case .file, .files:
                fileInput
            case .folder:
                folderInput
            case .camera:
                cameraInput
            case .microphone:
                microphoneInput
            case .screen:
                screenInput
            case .none:
                Label("No input needed. Run the tool to produce a result.", systemImage: "sparkles")
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.mutedForeground)
            }
        }
    }

    private var textInput: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: inputBinding)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .focused($editingInput)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 140)
                    .background(TKTheme.muted)
                    .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous)
                            .stroke(TKTheme.fieldLine.opacity(0.55), lineWidth: 0.75)
                    )
                    .accessibilityLabel("Input text")
                    .accessibilityIdentifier("inputText")
                if input.isEmpty {
                    Text(spec.hint ?? "Type or paste your text")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(TKTheme.mutedForeground.opacity(0.7))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }

            HStack(spacing: 10) {
                Text("\(input.count) characters · \(TKFormat.bytes(input.utf8.count))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(TKTheme.mutedForeground)
                Spacer()
                Button {
                    importing = true
                } label: {
                    Label("Open Text File", systemImage: "doc.text")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .disabled(busy)
            }
        }
    }

    private var fileInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            importedFileList
            HStack(spacing: 10) {
                Button {
                    importing = true
                } label: {
                    Label(spec.input == .files ? "Add Files" : "Choose File", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("input.file")

                if spec.id == "qr-scanner" {
                    Button {
                        captureKind = .qr
                    } label: {
                        Label("Scan with Camera", systemImage: "qrcode.viewfinder")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(TKTheme.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                }
                Spacer(minLength: 0)
            }
            if importedFiles.isEmpty {
                Text(emptyFileHint)
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
            }
        }
    }

    private var folderInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !importedFiles.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(importedFiles.prefix(12), id: \.name) { file in
                        HStack(spacing: 8) {
                            Image(systemName: TKFileGlyph.symbol(for: file.name))
                                .foregroundStyle(TKTheme.accentInk)
                                .frame(width: 20)
                            Text(file.name)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(TKFormat.bytes(file.data.count))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(TKTheme.mutedForeground)
                        }
                    }
                    if importedFiles.count > 12 {
                        Text("and \(importedFiles.count - 12) more")
                            .font(.caption)
                            .foregroundStyle(TKTheme.mutedForeground)
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    importing = true
                } label: {
                    Label("Choose Folder", systemImage: "folder")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                Spacer(minLength: 0)
            }
            Text(importedFiles.isEmpty ? "Scanning happens only in the folder you pick, up to 1,000 files or 1 GB." : "\(importedFiles.count) files ready")
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground)
        }
    }

    private var cameraInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            importedFileList
            HStack(spacing: 10) {
                Button {
                    captureKind = cameraKind
                } label: {
                    Label(cameraKind == .video ? "Record Video" : "Take Photo", systemImage: cameraKind == .video ? "video.fill" : "camera.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)

                Button {
                    importing = true
                } label: {
                    Label("Choose File", systemImage: "doc")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                Spacer(minLength: 0)
            }
            Text(importedFiles.isEmpty ? "The camera opens only when you tap. Permission is asked at that moment." : "Captured. Run the tool to process it.")
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground)
        }
    }

    private var microphoneInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            importedFileList
            HStack(spacing: 10) {
                Button {
                    captureKind = .voice
                } label: {
                    Label("Record Voice Memo", systemImage: "mic.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)

                Button {
                    importing = true
                } label: {
                    Label("Choose Audio File", systemImage: "waveform")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                Spacer(minLength: 0)
            }
            Text(importedFiles.isEmpty ? "Recording starts only when you tap. Denied permission shows how to allow it." : "Recording ready. Run the tool to process it.")
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground)
        }
    }

    private var screenInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            importedFileList
            HStack(spacing: 10) {
                Button {
                    captureKind = .screen
                } label: {
                    Label("Record Screen", systemImage: "record.circle")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)

                Button {
                    importing = true
                } label: {
                    Label("Choose Video File", systemImage: "film")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                Spacer(minLength: 0)
            }
            Text(importedFiles.isEmpty ? "Recording stops when you leave ToolKit. Only this app's screen is captured." : "Recording ready. Run the tool to process it.")
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground)
        }
    }

    @ViewBuilder
    private var importedFileList: some View {
        if !importedFiles.isEmpty {
            VStack(spacing: 8) {
                ForEach(Array(importedFiles.enumerated()), id: \.offset) { index, file in
                    HStack(spacing: 10) {
                        if let image = TKPlatformImage(data: file.data),
                           ["png", "jpg", "jpeg", "webp", "heic", "gif"].contains((file.name as NSString).pathExtension.lowercased()) {
                            Image(tkImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 38, height: 38)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            Image(systemName: TKFileGlyph.symbol(for: file.name))
                                .font(.body)
                                .foregroundStyle(TKTheme.accentInk)
                                .frame(width: 38, height: 38)
                                .background(TKTheme.secondary)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(file.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(TKTheme.foreground)
                                .lineLimit(1)
                            Text(TKFormat.bytes(file.data.count))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(TKTheme.mutedForeground)
                        }
                        Spacer(minLength: 4)
                        Button {
                            removeFile(at: index)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(TKTheme.mutedForeground)
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                        .accessibilityLabel("Remove \(file.name)")
                    }
                }
            }
        }
    }

    private var emptyFileHint: String {
        switch spec.input {
        case .files: return "Add one or more files. They stay on this device."
        case .camera: return "No capture yet. Take a photo or choose a file."
        case .microphone: return "No recording yet. Record a memo or choose an audio file."
        case .screen: return "No recording yet. Record the screen or choose a video file."
        default: return "No file selected. Files stay on this device."
        }
    }

    private var cameraKind: CaptureKind {
        if spec.preview == .video || spec.exports.contains("mp4") || spec.exports.contains("mov") || spec.exports.contains("webm") {
            return .video
        }
        return .photo
    }

    // MARK: Options

    @ViewBuilder
    private var optionsCard: some View {
        let visible = (spec.options ?? []).filter(isShown)
        if !visible.isEmpty || spec.id == "video-converter" {
            SectionCard(title: "Options") {
                VStack(alignment: .leading, spacing: 14) {
                    if spec.id == "video-converter" {
                        videoFormatPicker
                    }
                    ForEach(visible) { opt in
                        OptionField(opt: opt, values: $optionValues, unavailableValues: unavailableChoices(for: opt)) {
                            invalidateResult()
                        }
                    }
                    if spec.id == "image-optimizer" || spec.id == "batch-images" {
                        Text("WebP encoding is not available on this device, so PNG is selected.")
                            .font(.caption)
                            .foregroundStyle(TKTheme.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var videoFormatPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Output format")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(TKTheme.foreground)
            Picker(
                "Output format",
                selection: Binding(
                    get: { optionValues["format"]?.stringValue ?? "mp4" },
                    set: {
                        optionValues["format"] = .string($0)
                        invalidateResult()
                    }
                )
            ) {
                Text("MP4").tag("mp4")
                Text("MOV").tag("mov")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .tint(TKTheme.accentInk)
            Text("WebM is not available on this device. MP4 plays everywhere.")
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground)
        }
    }

    private func unavailableChoices(for opt: OptionSpec) -> Set<String> {
        guard opt.options?.contains(where: { $0.value == "webp" }) == true else { return [] }
        return ["webp"]
    }

    private var defaultOptionValues: [String: OptionValue] {
        var values = spec.optionBag().values
        if spec.id == "image-optimizer" || spec.id == "batch-images",
           values["format"]?.stringValue?.lowercased() == "webp" {
            values["format"] = .string("png")
        }
        if spec.id == "video-converter", values["format"] == nil {
            values["format"] = .string("mp4")
        }
        return values
    }

    private func isShown(_ opt: OptionSpec) -> Bool {
        guard let condition = opt.showWhen else { return true }
        let current = optionValues[condition.key]?.stringValue
            ?? (spec.options ?? []).first { $0.key == condition.key }?.default?.stringValue
            ?? ""
        return current == condition.equals.stringValue
    }

    // MARK: Result

    private func resultCard(_ out: ToolOutput) -> some View {
        SectionCard(title: "Result") {
            VStack(alignment: .leading, spacing: 14) {
                ResultPreview(spec: spec, output: out)

                if let notice = out.notice {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(TKTheme.accentInk)
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(TKTheme.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !out.files.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(Array(out.files.enumerated()), id: \.offset) { index, file in
                            ResultFileRow(
                                file: file,
                                url: shareURLs.indices.contains(index) ? shareURLs[index] : nil,
                                onSave: {
                                    saveTarget = .file(index)
                                    exporting = true
                                }
                            )
                        }
                    }
                }

                if !out.metadata.isEmpty {
                    metadataView(out)
                }

                actions(out)
            }
        }
    }

    private func metadataView(_ out: ToolOutput) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(out.metadata.keys.sorted().prefix(14)), id: \.self) { key in
                    HStack(alignment: .top, spacing: 12) {
                        Text(key)
                            .font(.caption)
                            .foregroundStyle(TKTheme.mutedForeground)
                        Spacer(minLength: 8)
                        Text(metadataText(out.metadata[key]))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(TKTheme.foreground)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .padding(.top, 8)
            .accessibilityIdentifier("tool.metadata")
        } label: {
            Text("Details")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(TKTheme.foreground)
        }
        .tint(TKTheme.mutedForeground)
    }

    private func actions(_ out: ToolOutput) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let text = out.text, !text.isEmpty {
                    Button {
                        copyText(text)
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(TKTheme.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tool.copy")
                }

                if !shareURLs.isEmpty {
                    ShareLink(items: shareURLs) {
                        Label(shareURLs.count > 1 ? "Share All" : "Share", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(TKTheme.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if out.text != nil || !out.files.isEmpty {
                    Button {
                        saveTarget = out.files.isEmpty ? .text : .file(0)
                        exporting = true
                    } label: {
                        Label("Save", systemImage: "arrow.down.circle")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(TKTheme.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            if copied {
                Label("Copied to the clipboard", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(TKTheme.success)
                    .transition(.opacity)
            }
        }
    }

    private func metadataText(_ value: MetadataValue?) -> String {
        switch value {
        case .string(let text): return text
        case .number(let number):
            return number.truncatingRemainder(dividingBy: 1) == 0 ? String(Int64(number)) : String(number)
        case .bool(let flag): return flag ? "true" : "false"
        case nil: return ""
        }
    }

    // MARK: Sticky action bar

    private var actionBar: some View {
        VStack(spacing: 10) {
            if busy {
                ProgressStrip(value: progress, label: progressLabel)
            }
            HStack(spacing: 10) {
                if busy {
                    Button {
                        cancelRun()
                    } label: {
                        Label("Cancel", systemImage: "xmark")
                            .font(.headline)
                            .foregroundStyle(TKTheme.foreground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(TKTheme.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("cancelTool")
                } else {
                    TKPrimaryButton("Run", systemImage: "play.fill", action: run)
                        .disabled(unsupportedReason != nil)
                        .accessibilityIdentifier("runTool")
                }

                Button {
                    reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.headline)
                        .foregroundStyle(TKTheme.foreground)
                        .frame(width: 50, height: 50)
                        .background(TKTheme.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityLabel("Reset input and options")
                .accessibilityIdentifier("resetTool")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(TKTheme.border)
                .frame(height: 0.5)
        }
    }

    // MARK: Actions

    private func applyCapture(_ result: CaptureResult) {
        if !result.files.isEmpty { importedFiles = result.files }
        if let text = result.text, !text.isEmpty { input = text }
        invalidateResult()
        pendingAutoRun = true
    }

    private func invalidateResult() {
        output = nil
        errorText = nil
        copied = false
        progress = 0
        progressLabel = nil
        shareURLs = []
    }

    private func reset() {
        input = ""
        importedFiles = []
        optionValues = defaultOptionValues
        invalidateResult()
        TKHaptic.tap()
    }

    private func cancelRun() {
        cancellation?.cancel()
        runTask?.cancel()
        runTask = nil
        cancellation = nil
        busy = false
        progress = 0
        progressLabel = nil
        errorText = "Cancelled."
    }

    private func run() {
        guard !busy, unsupportedReason == nil else { return }
        editingInput = false

        if spec.input == .text, input.utf8.count > 10 * 1024 * 1024 {
            errorText = "Choose text no larger than 10 MiB."
            return
        }

        errorText = nil
        output = nil
        copied = false
        shareURLs = []
        busy = true
        progress = 0
        progressLabel = nil

        let specCopy = spec
        let textCopy: String? = spec.input == .text ? input : (input.isEmpty ? nil : input)
        let filesCopy = importedFiles
        let valuesCopy = optionValues
        let flag = CancellationFlag()
        cancellation = flag

        let sink = CallbackProgressSink(isCancelled: { flag.isCancelled }) { fraction, label in
            Task { @MainActor in
                progress = fraction
                progressLabel = label
            }
        }

        runTask = Task { @MainActor in
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try await EngineRegistry.run(
                        spec: specCopy,
                        text: textCopy,
                        files: filesCopy,
                        userValues: valuesCopy,
                        progress: sink
                    )
                }.value
                guard !flag.isCancelled else { return }
                busy = false
                output = result
                prepareShare(result)
                model.recordRecent(specCopy.id)
                TKHaptic.success()
            } catch let engineError as EngineError {
                guard !flag.isCancelled, engineError != .cancelled else { return }
                busy = false
                errorText = engineError.errorDescription ?? "The tool could not finish."
                TKHaptic.error()
            } catch {
                guard !flag.isCancelled else { return }
                busy = false
                errorText = error.localizedDescription
                TKHaptic.error()
            }
            cancellation = nil
            runTask = nil
        }
    }

    private func prepareShare(_ out: ToolOutput) {
        var urls: [URL] = []
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolKitShare/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if !out.files.isEmpty {
            for file in out.files {
                let url = directory.appendingPathComponent(file.name)
                if (try? file.data.write(to: url)) != nil {
                    urls.append(url)
                }
            }
        } else if let text = out.text, !text.isEmpty {
            let url = directory.appendingPathComponent("\(spec.id)-result.txt")
            if (try? Data(text.utf8).write(to: url)) != nil {
                urls.append(url)
            }
        }
        shareURLs = urls
    }

    private func copyText(_ text: String) {
        if TKClipboard.copy(text) {
            withAnimation(.easeOut(duration: 0.15)) { copied = true }
            Task {
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                withAnimation(.easeOut(duration: 0.2)) { copied = false }
            }
        }
    }

    private func removeFile(at index: Int) {
        guard importedFiles.indices.contains(index) else { return }
        importedFiles.remove(at: index)
        invalidateResult()
    }

    // MARK: Import

    private var allowedTypes: [UTType] {
        if spec.input == .folder { return [.folder] }
        var types: [UTType] = []
        for value in spec.accepts ?? [] {
            switch value {
            case "image/*": types.append(.image)
            case "application/pdf": types.append(.pdf)
            case "audio/*": types.append(.audio)
            case "video/*": types.append(.movie)
            case "*/*": types.append(.data)
            default:
                if let type = UTType(filenameExtension: value.trimmingCharacters(in: CharacterSet(charactersIn: "."))) {
                    types.append(type)
                }
            }
        }
        return types.isEmpty ? [.data] : types
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            if !isCancellation(error) { errorText = error.localizedDescription }
        case .success(let urls):
            guard !urls.isEmpty else { return }
            let isFolder = spec.input == .folder
            Task {
                let bytes = await Task.detached(priority: .userInitiated) { () -> [NamedBytes] in
                    var collected: [NamedBytes] = []
                    var total = 0
                    let limit = 1024 * 1024 * 1024
                    let perFile = 500 * 1024 * 1024

                    if isFolder {
                        for base in urls {
                            let granted = base.startAccessingSecurityScopedResource()
                            defer { if granted { base.stopAccessingSecurityScopedResource() } }
                            guard let enumerator = FileManager.default.enumerator(
                                at: base,
                                includingPropertiesForKeys: [.isRegularFileKey]
                            ) else { continue }
                            for case let fileURL as URL in enumerator {
                                guard collected.count < 1000, total < limit else { break }
                                guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                                guard let data = try? Data(contentsOf: fileURL), data.count <= perFile else { continue }
                                total += data.count
                                collected.append(NamedBytes(name: fileURL.lastPathComponent, data: data))
                            }
                        }
                    } else {
                        for url in urls {
                            let granted = url.startAccessingSecurityScopedResource()
                            defer { if granted { url.stopAccessingSecurityScopedResource() } }
                            guard let data = try? Data(contentsOf: url), data.count <= perFile else { continue }
                            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.identifier
                            collected.append(NamedBytes(name: url.lastPathComponent, data: data, typeIdentifier: type))
                        }
                    }
                    return collected
                }.value

                if bytes.isEmpty {
                    errorText = "That file could not be read. Files over 500 MB are not imported."
                    return
                }
                if isFolder || spec.input == .files {
                    importedFiles.append(contentsOf: bytes)
                } else {
                    importedFiles = Array(bytes.prefix(1))
                }
                invalidateResult()
            }
        }
    }

    private func isCancellation(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError
    }

    // MARK: Export

    private var exportDocument: BytesDocument {
        switch saveTarget {
        case .file(let index):
            if let files = output?.files, files.indices.contains(index) {
                return BytesDocument(data: files[index].data)
            }
            return BytesDocument(data: Data())
        case .text:
            return BytesDocument(data: Data((output?.text ?? "").utf8))
        }
    }

    private var exportType: UTType {
        if case .file(let index) = saveTarget,
           let files = output?.files,
           files.indices.contains(index) {
            let name = files[index].name
            if let type = UTType(filenameExtension: (name as NSString).pathExtension) { return type }
        }
        if let first = spec.exports.first, let type = UTType(filenameExtension: first) { return type }
        return .plainText
    }

    private var exportName: String {
        if case .file(let index) = saveTarget,
           let files = output?.files,
           files.indices.contains(index) {
            return files[index].name
        }
        return "\(spec.id)-result.txt"
    }
}

// MARK: - Result file row

struct ResultFileRow: View {
    let file: NamedBytes
    let url: URL?
    let onSave: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: TKFileGlyph.symbol(for: file.name))
                .font(.body)
                .foregroundStyle(TKTheme.accentInk)
                .frame(width: 36, height: 36)
                .background(TKTheme.secondary)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(TKTheme.foreground)
                    .lineLimit(1)
                Text(TKFormat.bytes(file.data.count))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(TKTheme.mutedForeground)
            }

            Spacer(minLength: 4)

            if let url {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TKTheme.accentInk)
                        .frame(width: 32, height: 32)
                        .background(TKTheme.secondary)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Share \(file.name)")
            }

            Button(action: onSave) {
                Image(systemName: "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TKTheme.accentInk)
                    .frame(width: 32, height: 32)
                    .background(TKTheme.secondary)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save \(file.name)")
        }
        .padding(8)
        .background(TKTheme.secondary.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
    }
}

// MARK: - Export document

struct BytesDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
