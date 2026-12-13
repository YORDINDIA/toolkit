import SwiftUI
import AVFoundation
import AVKit
#if canImport(PDFKit)
import PDFKit
#endif
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Formatting

enum TKFormat {
    static func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

enum TKFileGlyph {
    static func symbol(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "webp", "gif", "heic", "tiff", "bmp", "avif": return "photo"
        case "pdf": return "doc.richtext"
        case "mp3", "m4a", "wav", "aac", "flac", "ogg", "aiff": return "waveform"
        case "mp4", "mov", "webm", "mkv", "m4v": return "film"
        case "zip", "gz", "tar", "7z": return "archivebox"
        case "json": return "curlybraces"
        case "csv", "tsv", "xlsx": return "tablecells"
        case "html", "css", "js", "swift", "py", "ts", "rs", "go": return "chevron.left.forwardslash.chevron.right"
        case "svg": return "square.on.circle"
        case "txt", "md", "log": return "doc.text"
        default: return "doc"
        }
    }
}

// MARK: - Result preview

struct ResultPreview: View {
    let spec: ToolSpec
    let output: ToolOutput

    private var text: String {
        output.text ?? output.preview?.text ?? output.preview?.html ?? ""
    }

    private var data: Data? {
        output.preview?.data ?? output.files.first?.data
    }

    var body: some View {
        switch spec.preview {
        case .image:
            if let data, let image = TKPlatformImage(data: data) {
                ResultImageView(image: image)
                    .accessibilityIdentifier("preview.image")
            } else {
                Text("The result image is in the output file.")
                    .font(.subheadline)
                    .foregroundStyle(TKTheme.mutedForeground)
                    .accessibilityIdentifier("preview.image")
            }

        case .pdf:
            if let data, let document = PDFDocument(data: data) {
                PDFResultView(data: data)
                    .frame(minHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
                    .accessibilityIdentifier("preview.pdf")
                Text("\(document.pageCount) page\(document.pageCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(TKTheme.mutedForeground)
            } else {
                ResultTextBlock(text: text, design: .monospaced)
            }

        case .audio:
            AudioResultView(
                name: output.files.first?.name ?? output.preview?.caption ?? "audio-result.m4a",
                data: output.files.first?.data ?? output.preview?.data
            )
            .accessibilityIdentifier("preview.audio")

        case .video:
            VideoResultView(
                name: output.files.first?.name ?? "video-result.mp4",
                data: output.files.first?.data
            )
            .accessibilityIdentifier("preview.video")

        case .color:
            VStack(alignment: .leading, spacing: 12) {
                if let data, let image = TKPlatformImage(data: data) {
                    ResultImageView(image: image)
                }
                if !TKTextScan.hexColors(in: text).isEmpty {
                    ColorPaletteView(hexes: TKTextScan.hexColors(in: text))
                }
                ResultTextBlock(text: text, design: .monospaced)
            }

        case .diff:
            DiffResultView(text: text)
                .accessibilityIdentifier("preview.diff")

        case .table, .chart:
            TableResultView(rows: TKTextScan.tableRows(in: text))
                .accessibilityIdentifier("preview.table")

        case .code, .html:
            VStack(alignment: .leading, spacing: 8) {
                ResultTextBlock(text: text, design: .monospaced)
                if spec.preview == .html {
                    Text("Preview shows text only. Styles and scripts are not applied.")
                        .font(.caption)
                        .foregroundStyle(TKTheme.mutedForeground)
                }
            }

        case .mixed, .text, .none:
            if text.isEmpty {
                if !output.files.isEmpty {
                    Text("The result is ready as \(output.files.map(\.name).joined(separator: ", ")).")
                        .font(.subheadline)
                        .foregroundStyle(TKTheme.mutedForeground)
                } else {
                    Label("Complete. Use Copy, Share, or Save.", systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(TKTheme.mutedForeground)
                        .accessibilityIdentifier("preview.none")
                }
            } else {
                ResultTextBlock(text: text, design: .monospaced)
            }
        }
    }
}

// MARK: - Image

struct CheckerboardBackground: View {
    var square: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            let columns = Int(ceil(size.width / square))
            let rows = Int(ceil(size.height / square))
            for row in 0..<max(rows, 1) {
                for column in 0..<max(columns, 1) where (row + column) % 2 == 1 {
                    let rect = CGRect(
                        x: CGFloat(column) * square,
                        y: CGFloat(row) * square,
                        width: square,
                        height: square
                    )
                    context.fill(Path(rect), with: .color(TKTheme.muted))
                }
            }
        }
        .background(TKTheme.background)
    }
}

struct ResultImageView: View {
    let image: TKPlatformImage
    @State private var zoomed = false

    var body: some View {
        ZStack {
            CheckerboardBackground()
            Image(tkImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 320)
                .padding(6)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 160)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
        .contentShape(Rectangle())
        .onTapGesture { zoomed = true }
        .accessibilityLabel("Result image")
        .accessibilityHint("Double tap to open a zoomed preview")
        .tkZoomCover(isPresented: $zoomed) {
            ImageZoomView(image: image)
        }
    }
}

struct ImageZoomView: View {
    let image: TKPlatformImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            ScrollView([.horizontal, .vertical]) {
                Image(tkImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .frame(maxWidth: .infinity)
                    .padding(24)
            }
            .ignoresSafeArea()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.55), in: Circle())
            }
            .padding()
            .accessibilityLabel("Close preview")
        }
        .gesture(
            MagnificationGesture()
                .onChanged { value in scale = min(max(lastScale * value, 1), 6) }
                .onEnded { _ in lastScale = scale }
        )
    }
}

private extension View {
    @ViewBuilder
    func tkZoomCover<Cover: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Cover) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }
}

// MARK: - PDF

struct PDFResultView: View {
    let data: Data

    var body: some View {
        #if os(iOS)
        PDFKitView(data: data)
            .background(Color(white: 0.12))
        #else
        PDFKitView(data: data)
            .background(Color(white: 0.12))
        #endif
    }
}

#if canImport(PDFKit)
#if os(iOS)
private struct PDFKitView: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data: data)
        view.autoScales = true
        view.backgroundColor = UIColor(white: 0.12, alpha: 1)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document == nil { uiView.document = PDFDocument(data: data) }
    }
}
#else
private struct PDFKitView: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data: data)
        view.autoScales = true
        view.backgroundColor = NSColor(white: 0.12, alpha: 1)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document == nil { nsView.document = PDFDocument(data: data) }
    }
}
#endif
#endif

// MARK: - Audio

@MainActor
final class AudioPreviewModel: ObservableObject {
    @Published var isPlaying = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var failed = false

    private var player: AVAudioPlayer?
    private var ticker: Timer?
    private var loaded = false

    func load(_ data: Data, name: String) {
        guard !loaded else { return }
        loaded = true
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolkit-preview-\(UUID().uuidString)-\(name)")
        do {
            try data.write(to: url)
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            self.player = player
            duration = player.duration
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
        } catch {
            failed = true
        }
    }

    func toggle() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            stopTicker()
        } else {
            if player.currentTime >= player.duration { player.currentTime = 0 }
            player.play()
            isPlaying = true
            startTicker()
        }
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
        isPlaying = false
        progress = 0
        stopTicker()
    }

    private func startTicker() {
        stopTicker()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.player else { return }
                self.progress = player.duration > 0 ? player.currentTime / player.duration : 0
                if !player.isPlaying && self.isPlaying {
                    self.isPlaying = false
                    self.stopTicker()
                }
            }
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }
}

struct AudioResultView: View {
    let name: String
    let data: Data?
    @StateObject private var model = AudioPreviewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    model.toggle()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .foregroundStyle(.black.opacity(0.92))
                        .frame(width: 44, height: 44)
                        .background(TKTheme.lime, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(model.failed)
                .accessibilityLabel(model.isPlaying ? "Pause audio" : "Play audio")

                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(TKTheme.foreground)
                        .lineLimit(1)
                    Text(model.failed ? "This file cannot be played here. Save or share it instead." : "\(TKFormat.duration(model.progress * model.duration)) / \(TKFormat.duration(model.duration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(TKTheme.mutedForeground)
                }
                Spacer(minLength: 0)
            }
            ProgressView(value: model.progress)
                .tint(TKTheme.accentInk)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TKTheme.secondary)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
        .onAppear {
            if let data { model.load(data, name: name) }
        }
        .onDisappear { model.stop() }
    }
}

// MARK: - Video

struct VideoResultView: View {
    let name: String
    let data: Data?
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    ZStack {
                        Color(white: 0.12)
                        VStack(spacing: 8) {
                            Image(systemName: "film")
                                .font(.title2)
                                .foregroundStyle(.white.opacity(0.8))
                            Text(failed ? "This video cannot be played here. Save or share it instead." : name)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                        }
                    }
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))

            Text(name)
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground)
                .lineLimit(1)
        }
        .onAppear {
            guard let data, player == nil else { return }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("toolkit-preview-\(UUID().uuidString)-\(name)")
            do {
                try data.write(to: url)
                player = AVPlayer(url: url)
            } catch {
                failed = true
            }
        }
        .onDisappear { player?.pause() }
    }
}

// MARK: - Text, diff, table, colors

struct ResultTextBlock: View {
    let text: String
    var design: Font.Design = .monospaced
    var identifier: String = "toolResult"

    var body: some View {
        ScrollView(.vertical) {
            Text(verbatim: text.isEmpty ? "(Empty result)" : text)
                .font(.system(.callout, design: design))
                .foregroundStyle(TKTheme.foreground)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .accessibilityIdentifier(identifier)
        }
        .frame(maxHeight: 420)
        .background(TKTheme.muted)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
    }
}

struct DiffResultView: View {
    let text: String

    private var lines: [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private func tint(_ line: String) -> Color {
        if line.hasPrefix("+++") || line.hasPrefix("---") { return TKTheme.mutedForeground }
        if line.hasPrefix("+") { return TKTheme.success }
        if line.hasPrefix("-") { return TKTheme.danger }
        if line.hasPrefix("@@") { return TKTheme.accentInk }
        return TKTheme.foreground
    }

    private func background(_ line: String) -> Color {
        if line.hasPrefix("+++") || line.hasPrefix("---") { return .clear }
        if line.hasPrefix("+") { return TKTheme.success.opacity(0.12) }
        if line.hasPrefix("-") { return TKTheme.danger.opacity(0.12) }
        if line.hasPrefix("@@") { return TKTheme.secondary }
        return .clear
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line.isEmpty ? " " : line)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(tint(line))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(background(line))
                }
            }
            .padding(.vertical, 6)
        }
        .frame(maxHeight: 420)
        .background(TKTheme.muted)
        .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous)
                .stroke(TKTheme.border, lineWidth: 0.5)
        )
    }
}

struct TableResultView: View {
    let rows: [[String]]

    var body: some View {
        if rows.isEmpty {
            Text("No table rows to preview.")
                .font(.subheadline)
                .foregroundStyle(TKTheme.mutedForeground)
        } else {
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(cell)
                                    .font(.system(.caption, design: index == 0 ? .default : .monospaced).weight(index == 0 ? .semibold : .regular))
                                    .foregroundStyle(index == 0 ? TKTheme.foreground : TKTheme.mutedForeground)
                                    .frame(minWidth: 92, alignment: .leading)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                            }
                        }
                        .background(index == 0 ? TKTheme.secondary : (index.isMultiple(of: 2) ? Color.clear : TKTheme.muted.opacity(0.5)))
                    }
                }
            }
            .frame(maxHeight: 360)
            .background(TKTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: TKRadius.control, style: .continuous)
                    .stroke(TKTheme.border, lineWidth: 0.5)
            )
        }
    }
}

struct ColorPaletteView: View {
    let hexes: [String]
    @State private var copiedHex: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Palette")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TKTheme.mutedForeground)
            HStack(spacing: 8) {
                ForEach(hexes.prefix(8), id: \.self) { hex in
                    Button {
                        _ = TKClipboard.copy(hex)
                        copiedHex = hex
                    } label: {
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(tkHexString: hex) ?? .gray)
                                .frame(height: 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(TKTheme.border, lineWidth: 0.5)
                                )
                            Text(copiedHex == hex ? "Copied" : hex)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(TKTheme.mutedForeground)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copy color \(hex)")
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Scanning

enum TKTextScan {
    static func hexColors(in text: String) -> [String] {
        var found: [String] = []
        let characters = Array(text)
        var index = 0
        while index + 6 < characters.count {
            if characters[index] == "#" {
                let candidate = String(characters[(index + 1)...(index + 6)])
                if candidate.allSatisfy({ $0.isHexDigit }) {
                    let hex = "#" + candidate.uppercased()
                    if !found.contains(hex) { found.append(hex) }
                    index += 7
                    continue
                }
            }
            index += 1
        }
        return found
    }

    static func tableRows(in text: String) -> [[String]] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let pipeLines = lines.filter { $0.contains("|") }
        if pipeLines.count >= 2 {
            var rows: [[String]] = []
            for line in pipeLines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.range(of: #"^\|?[\s:\-|]+\|?$"#, options: .regularExpression) != nil { continue }
                var cells = trimmed.split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                if cells.first?.isEmpty == true { cells.removeFirst() }
                if cells.last?.isEmpty == true { cells.removeLast() }
                if !cells.isEmpty { rows.append(cells) }
            }
            if !rows.isEmpty { return rows }
        }
        let csvLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if csvLines.count >= 2, csvLines.allSatisfy({ $0.contains(",") }) {
            return csvLines.map { line in
                line.split(separator: ",", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\""))) }
            }
        }
        let numbered = lines.filter { !$0.isEmpty }
        return numbered.isEmpty ? [] : numbered.map { [$0] }
    }
}

// MARK: - Clipboard

enum TKClipboard {
    static func copy(_ text: String) -> Bool {
        #if os(iOS)
        UIPasteboard.general.string = text
        return true
        #else
        let board = NSPasteboard.general
        board.clearContents()
        return board.setString(text, forType: .string)
        #endif
    }
}
