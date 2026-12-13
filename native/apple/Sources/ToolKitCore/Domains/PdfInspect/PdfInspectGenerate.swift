import Foundation
import PDFKit
import CoreGraphics
import Compression

// MARK: - Minimal ZIP reader (store + deflate via Compression)
// DOCX/PPTX are ZIP archives. Compression's COMPRESSION_ZLIB decode_buffer
// inflates raw deflate streams directly (verified against Python-produced
// raw deflate), which is exactly what ZIP entries store.

struct PdfInspectZipEntry {
    var name: String
    var compressionMethod: UInt16
    var compressedSize: Int
    var uncompressedSize: Int
    var localHeaderOffset: Int
}

enum PdfInspectZip {
    static func readEntries(_ data: Data) -> [PdfInspectZipEntry]? {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { return nil }
        // Find End Of Central Directory (scan last 64KB for 0x06054b50).
        var eocd: Int? = nil
        var i = max(0, bytes.count - 22 - 65536)
        while i + 22 <= bytes.count {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                eocd = i
            }
            i += 1
        }
        guard let eocd else { return nil }
        func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        func u32(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24 }
        let count = u16(eocd + 10)
        var offset = u32(eocd + 16)
        var entries: [PdfInspectZipEntry] = []
        for _ in 0..<count {
            guard offset + 46 <= bytes.count,
                  bytes[offset] == 0x50, bytes[offset + 1] == 0x4B, bytes[offset + 2] == 0x01, bytes[offset + 3] == 0x02 else { break }
            let method = UInt16(u16(offset + 10))
            let compSize = u32(offset + 20)
            let uncompSize = u32(offset + 24)
            let nameLen = u16(offset + 28)
            let extraLen = u16(offset + 30)
            let commentLen = u16(offset + 32)
            let localOffset = u32(offset + 42)
            guard offset + 46 + nameLen <= bytes.count else { break }
            let nameData = Data(bytes[(offset + 46)..<(offset + 46 + nameLen)])
            let name = String(data: nameData, encoding: .utf8) ?? ""
            entries.append(PdfInspectZipEntry(name: name, compressionMethod: method, compressedSize: compSize, uncompressedSize: uncompSize, localHeaderOffset: localOffset))
            offset += 46 + nameLen + extraLen + commentLen
        }
        return entries.isEmpty ? nil : entries
    }

    static func extract(_ data: Data, entry: PdfInspectZipEntry) -> Data? {
        let bytes = [UInt8](data)
        let off = entry.localHeaderOffset
        guard off + 30 <= bytes.count,
              bytes[off] == 0x50, bytes[off + 1] == 0x4B, bytes[off + 2] == 0x03, bytes[off + 3] == 0x04 else { return nil }
        func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        let nameLen = u16(off + 26)
        let extraLen = u16(off + 28)
        let start = off + 30 + nameLen + extraLen
        let end = start + entry.compressedSize
        guard end <= bytes.count else { return nil }
        let payload = Array(bytes[start..<end])
        if entry.compressionMethod == 0 {
            return Data(payload)
        }
        if entry.compressionMethod == 8 {
            return inflate(payload, expected: entry.uncompressedSize)
        }
        return nil
    }

    /// Largest XML part this reader inflates. A ZIP header can claim 4 GB.
    static let maxInflatedEntry = 64 * 1024 * 1024

    static func inflate(_ payload: [UInt8], expected: Int) -> Data? {
        guard expected > 0, expected <= maxInflatedEntry, !payload.isEmpty else { return nil }
        var dst = [UInt8](repeating: 0, count: expected)
        // The scratch buffer must be the size the framework reports. A fixed
        // 128 KiB buffer is smaller than the 131,216 bytes zlib needs.
        var scratch = [UInt8](repeating: 0, count: compression_decode_scratch_buffer_size(COMPRESSION_ZLIB))
        let produced = dst.withUnsafeMutableBufferPointer { out -> Int in
            payload.withUnsafeBufferPointer { input -> Int in
                guard let outBase = out.baseAddress, let inputBase = input.baseAddress else { return 0 }
                return scratch.withUnsafeMutableBufferPointer { scratchBuffer in
                    compression_decode_buffer(outBase, out.count, inputBase, input.count, scratchBuffer.baseAddress, COMPRESSION_ZLIB)
                }
            }
        }
        // Accept only an exact-size result; partial output would corrupt XML silently.
        guard produced == expected else { return nil }
        return Data(dst)
    }

    static func files(_ data: Data) -> [String: Data]? {
        guard let entries = readEntries(data) else { return nil }
        var out: [String: Data] = [:]
        for e in entries {
            if let d = extract(data, entry: e) { out[e.name] = d }
        }
        return out.isEmpty ? nil : out
    }
}

// MARK: - Line layout (mirrors web generate.ts buildTextPdf)

struct PdfInspectLine {
    var text: String
    var size: CGFloat
    var bold: Bool = false
    var gap: CGFloat = 0
    var indent: CGFloat = 0
    var color: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
}

enum PdfInspectLayout {
    static func buildPdf(lines: [PdfInspectLine], fontSize: CGFloat, margin: CGFloat, color: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)) throws -> Data {
        let pageW: CGFloat = 595.28, pageH: CGFloat = 841.89
        let maxWidth = pageW - margin * 2
        // Pre-wrap all lines to pages so pageCount is known for the builder.
        struct Placed { var text: String; var size: CGFloat; var bold: Bool; var x: CGFloat; var y: CGFloat; var color: (CGFloat, CGFloat, CGFloat) }
        var pages: [[Placed]] = [[]]
        var y = pageH - margin
        func wrap(_ line: PdfInspectLine) -> [String] {
            let font = PdfInspectDraw.helvetica(line.size, bold: line.bold)
            let words = line.text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            if words.isEmpty { return [""] }
            var out: [String] = []
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : "\(current) \(word)"
                if PdfInspectDraw.textWidth(candidate, font: font) <= maxWidth - line.indent {
                    current = candidate
                } else {
                    if !current.isEmpty { out.append(current) }
                    current = word
                }
            }
            if !current.isEmpty { out.append(current) }
            return out
        }
        for line in lines {
            for part in wrap(line) {
                let h = line.size * 1.35
                if y - h < margin {
                    pages.append([])
                    y = pageH - margin
                }
                let safe = part.map { ch -> Character in
                    if ch == "•" { return ch }
                    return (ch.isASCII && ch != "\n") ? ch : "?"
                }
                let text = String(safe)
                pages[pages.count - 1].append(Placed(text: text, size: line.size, bold: line.bold, x: margin + line.indent, y: y - line.size, color: line.color == (0, 0, 0) ? color : line.color))
                y -= h
            }
            y -= line.gap
        }
        let pageCount = max(1, pages.count)
        return try PdfInspectDraw.buildPdf(
            pageSize: { _ in CGSize(width: pageW, height: pageH) },
            draw: { ctx, i in
                guard i < pages.count else { return }
                for placed in pages[i] {
                    PdfInspectDraw.drawText(ctx, placed.text, x: placed.x, y: placed.y, size: placed.size, bold: placed.bold, color: placed.color)
                }
            },
            pageCount: pageCount
        )
    }

    static func plainLines(_ text: String, fontSize: CGFloat) -> [PdfInspectLine] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map {
            PdfInspectLine(text: String($0), size: fontSize)
        }
    }

    static func stripInline(_ s: String) -> String {
        var out = s
        out = out.replacingOccurrences(of: "!?\\[([^\\]]+)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: "\\*\\*([^*]+)\\*\\*", with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: "\\*([^*]+)\\*", with: "$1", options: .regularExpression)
        out = out.replacingOccurrences(of: "`([^`]+)`", with: "$1", options: .regularExpression)
        return out
    }

    static func markdownLines(_ md: String, fontSize: CGFloat) -> [PdfInspectLine] {
        var out: [PdfInspectLine] = []
        for raw in md.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                let level = line.prefix(while: { $0 == "#" }).count
                if level <= 6, line.count > level, line.dropFirst(level).first == " " {
                    out.append(PdfInspectLine(text: stripInline(String(line.dropFirst(level + 1))), size: fontSize + CGFloat(7 - level) * 2, bold: true, gap: 6))
                    continue
                }
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                out.append(PdfInspectLine(text: "• \(stripInline(String(line.dropFirst(2))))", size: fontSize, indent: 14))
            } else if line.range(of: #"^\d+[.)]\s"#, options: .regularExpression) != nil {
                out.append(PdfInspectLine(text: stripInline(line), size: fontSize, indent: 14))
            } else if line.hasPrefix("> ") {
                out.append(PdfInspectLine(text: stripInline(String(line.dropFirst(2))), size: fontSize, gap: 2, indent: 22))
            } else if line.hasPrefix("```") {
                out.append(PdfInspectLine(text: stripInline(String(line.dropFirst(3))), size: fontSize - 1, indent: 22, color: (0.2, 0.2, 0.3)))
            } else if line.isEmpty {
                out.append(PdfInspectLine(text: "", size: fontSize, gap: 4))
            } else {
                out.append(PdfInspectLine(text: stripInline(line), size: fontSize))
            }
        }
        return out
    }

    static func htmlDecode(_ s: String) -> String {
        var out = s
        out = out.replacingOccurrences(of: "&nbsp;", with: " ")
        out = out.replacingOccurrences(of: "&amp;", with: "&")
        out = out.replacingOccurrences(of: "&lt;", with: "<")
        out = out.replacingOccurrences(of: "&gt;", with: ">")
        out = out.replacingOccurrences(of: "&quot;", with: "\"")
        out = out.replacingOccurrences(of: "&#39;", with: "'")
        out = out.replacingOccurrences(of: "&apos;", with: "'")
        return out
    }

    static func htmlLines(_ html: String, fontSize: CGFloat) -> [PdfInspectLine] {
        // Subset parser: block tags h1-h6/p/li/blockquote/br plus containers.
        var out: [PdfInspectLine] = []
        var currentTag: String? = nil
        var currentText = ""
        var skipDepth = 0
        func flush() {
            guard let tag = currentTag else { return }
            let text = htmlDecode(currentText).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            var line: PdfInspectLine?
            if tag.first == "h", let level = Int(String(tag.dropFirst())), (1...6).contains(level) {
                line = PdfInspectLine(text: text, size: fontSize + CGFloat(7 - level) * 2, bold: true, gap: 6)
            } else if tag == "p" || tag == "blockquote" {
                line = PdfInspectLine(text: text, size: fontSize, gap: tag == "blockquote" ? 2 : 0, indent: tag == "blockquote" ? 22 : 0)
            } else if tag == "li" {
                line = PdfInspectLine(text: text, size: fontSize, indent: 14)
            } else if tag == "br" {
                line = PdfInspectLine(text: "", size: fontSize)
            }
            if let line, !line.text.isEmpty || line.gap > 0 { out.append(line) }
            currentTag = nil
            currentText = ""
        }
        var i = html.startIndex
        while i < html.endIndex {
            if html[i] == "<", let close = html[i...].firstIndex(of: ">") {
                let inside = String(html[html.index(after: i)..<close]).trimmingCharacters(in: .whitespaces)
                let closing = inside.hasPrefix("/")
                let tagName = inside.drop(while: { $0 == "/" }).prefix(while: { $0.isLetter || $0.isNumber }).lowercased()
                if ["script", "style", "iframe", "object", "embed"].contains(tagName) {
                    skipDepth += closing ? -1 : 1
                    if skipDepth < 0 { skipDepth = 0 }
                } else if skipDepth == 0 {
                    let blockTags = ["h1", "h2", "h3", "h4", "h5", "h6", "p", "li", "blockquote", "br"]
                    if blockTags.contains(tagName) {
                        if closing { flush() }
                        else {
                            flush()
                            currentTag = tagName
                            if tagName == "br" { flush() }
                        }
                    }
                }
                i = html.index(after: close)
            } else {
                if skipDepth == 0 {
                    if currentTag != nil { currentText.append(html[i]) }
                }
                i = html.index(after: i)
            }
        }
        flush()
        if out.isEmpty {
            let stripped = htmlDecode(html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression))
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if !stripped.isEmpty {
                out.append(PdfInspectLine(text: stripped, size: fontSize))
            }
        }
        return out
    }
}

// MARK: - DOCX / PPTX XML text extraction

private final class PdfInspectXmlCollector: NSObject, XMLParserDelegate {
    var paragraphs: [(style: String, text: String)] = []
    private var inParagraph = false
    private var currentStyle = ""
    private var currentText = ""
    private var capturing = false
    let paragraphElement: String
    let textElement: String
    let styleElement: String?

    init(paragraphElement: String, textElement: String, styleElement: String?) {
        self.paragraphElement = paragraphElement
        self.textElement = textElement
        self.styleElement = styleElement
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = qName ?? elementName
        if name == paragraphElement {
            inParagraph = true
            currentText = ""
            currentStyle = ""
        } else if inParagraph, let styleElement, name == styleElement {
            currentStyle = attributeDict["w:val"] ?? attributeDict.values.first ?? ""
        } else if name == textElement {
            capturing = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturing { currentText += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = qName ?? elementName
        if name == textElement { capturing = false }
        if name == paragraphElement, inParagraph {
            paragraphs.append((currentStyle, currentText))
            inParagraph = false
            capturing = false
        }
    }
}

enum PdfInspectOffice {
    static func docxLines(_ data: Data, fontSize: CGFloat) throws -> [PdfInspectLine] {
        guard let files = PdfInspectZip.files(data), let xml = files["word/document.xml"] else {
            throw EngineError.invalidInput(slug: "docx-to-pdf", message: "This DOCX has no word/document.xml.")
        }
        let collector = PdfInspectXmlCollector(paragraphElement: "w:p", textElement: "w:t", styleElement: "w:pStyle")
        let parser = XMLParser(data: xml)
        parser.delegate = collector
        _ = parser.parse()
        // Fallback: namespace prefixes can differ; retry with local names via regex-free scan.
        var paragraphs = collector.paragraphs
        if paragraphs.allSatisfy({ $0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let c2 = PdfInspectXmlCollector(paragraphElement: "p", textElement: "t", styleElement: "pStyle")
            // XMLParser with namespaces off reports qualified names; local-name retry below.
            let text = String(data: xml, encoding: .utf8) ?? ""
            paragraphs = extractByLocalName(xml: text, paragraph: "p", textTag: "t")
            _ = c2
        }
        var out: [PdfInspectLine] = []
        for p in paragraphs {
            let text = p.text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            var size = fontSize
            var bold = false
            if p.style.hasPrefix("Heading"), let lvl = Int(p.style.dropFirst(7)), (1...6).contains(lvl) {
                size = fontSize + CGFloat(7 - min(6, lvl)) * 2
                bold = true
            }
            out.append(PdfInspectLine(text: text, size: size, bold: bold, gap: 2))
        }
        return out
    }

    static func extractByLocalName(xml: String, paragraph: String, textTag: String) -> [(style: String, text: String)] {
        // Handles arbitrary namespace prefixes: match <prefix:paragraph> ... <prefix:text>.
        var out: [(String, String)] = []
        let ns = (try? NSRegularExpression(pattern: "<(?:[A-Za-z0-9]+:)?\(paragraph)(?:\\s[^>]*)?>(.*?)</(?:[A-Za-z0-9]+:)?\(paragraph)>", options: [.dotMatchesLineSeparators])) 
        guard let ns else { return out }
        let range = NSRange(xml.startIndex..., in: xml)
        for m in ns.matches(in: xml, range: range) {
            guard m.numberOfRanges > 1, let bodyRange = Range(m.range(at: 1), in: xml) else { continue }
            let body = String(xml[bodyRange])
            let textRe = try! NSRegularExpression(pattern: "<(?:[A-Za-z0-9]+:)?\(textTag)(?:\\s[^>]*)?>([^<]*)</(?:[A-Za-z0-9]+:)?\(textTag)>", options: [.dotMatchesLineSeparators])
            var joined = ""
            for tm in textRe.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
                if let r = Range(tm.range(at: 1), in: body) { joined += String(body[r]) }
            }
            let styleRe = try! NSRegularExpression(pattern: "pStyle[^>]*?w:val=\"([^\"]+)\"|pStyle[^>]*?val=\"([^\"]+)\"")
            var style = ""
            if let sm = styleRe.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)) {
                for gi in 1..<sm.numberOfRanges {
                    if let r = Range(sm.range(at: gi), in: body) { style = String(body[r]); break }
                }
            }
            out.append((style, PdfInspectLayout.htmlDecode(joined)))
        }
        return out
    }

    static func pptxLines(_ data: Data, fontSize: CGFloat) throws -> [PdfInspectLine] {
        guard let files = PdfInspectZip.files(data) else {
            throw EngineError.invalidInput(slug: "pptx-to-pdf", message: "This PPTX has no slide XML.")
        }
        let slides = files.keys.filter { key in
            key.range(of: #"^ppt/slides/slide\d+\.xml$"#, options: .regularExpression) != nil
        }.sorted {
            let a = Int($0.filter { $0.isNumber }) ?? 0
            let b = Int($1.filter { $0.isNumber }) ?? 0
            return a < b
        }
        guard !slides.isEmpty else {
            throw EngineError.invalidInput(slug: "pptx-to-pdf", message: "This PPTX has no slide XML.")
        }
        var out: [PdfInspectLine] = []
        for (idx, slide) in slides.enumerated() {
            if idx > 0 { out.append(PdfInspectLine(text: "", size: fontSize)) }
            out.append(PdfInspectLine(text: "Slide \(idx + 1)", size: fontSize + 4, bold: true, gap: 4))
            let xml = String(data: files[slide] ?? Data(), encoding: .utf8) ?? ""
            let collector = PdfInspectXmlCollector(paragraphElement: "a:p", textElement: "a:t", styleElement: nil)
            let parser = XMLParser(data: files[slide] ?? Data())
            parser.delegate = collector
            _ = parser.parse()
            var texts = collector.paragraphs.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if texts.isEmpty {
                texts = extractByLocalName(xml: xml, paragraph: "p", textTag: "t").map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
            for t in texts {
                out.append(PdfInspectLine(text: PdfInspectLayout.htmlDecode(t), size: fontSize, gap: 1, indent: 10))
            }
        }
        return out
    }
}

// MARK: - text/markdown/html/docx/pptx engines

enum PdfInspectGenerate {
    static func run(slug: String, input: ToolInput, source: String) async throws -> ToolOutput {
        let o = input.options
        let fontSize = CGFloat(max(6, o.double("fontSize", default: slug == "pptx-to-pdf" ? 14 : 12)))
        let margin = CGFloat(max(0, o.double("margin", default: 56)))
        var lines: [PdfInspectLine] = []
        var name = "document.pdf"
        var notice: String? = nil
        var lineCountMeta = 0

        switch source {
        case "docx":
            let file = try PdfInspectSupport.firstFile(slug, input)
            lines = try PdfInspectOffice.docxLines(file.data, fontSize: fontSize)
            guard !lines.isEmpty else {
                throw PdfInspectSupport.invalid(slug, "No paragraphs were found in this DOCX.")
            }
            lineCountMeta = lines.count
            name = (file.name as NSString).deletingPathExtension + ".pdf"
            notice = "Paragraph text and heading levels are preserved. Tables, images and columns are flattened into reading order."
        case "pptx":
            let file = try PdfInspectSupport.firstFile(slug, input)
            lines = try PdfInspectOffice.pptxLines(file.data, fontSize: fontSize)
            lineCountMeta = lines.count
            name = (file.name as NSString).deletingPathExtension + ".pdf"
            notice = "Slide text is placed one slide per section. Shapes, images and themes are not rendered."
        case "html":
            let raw = input.text ?? ""
            guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw PdfInspectSupport.invalid(slug, "Paste some HTML first.")
            }
            lines = PdfInspectLayout.htmlLines(raw, fontSize: fontSize)
            name = "page.pdf"
            lineCountMeta = raw.count
            notice = "Scripts, iframes and external resources are removed. Only text and basic structure are printed; full CSS layout is not rendered."
        case "markdown":
            let md = input.text ?? ""
            guard !md.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw PdfInspectSupport.invalid(slug, "Type some Markdown first.")
            }
            lines = PdfInspectLayout.markdownLines(md, fontSize: fontSize)
            name = "markdown.pdf"
            lineCountMeta = md.count
        default:
            let text = input.text ?? ""
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw PdfInspectSupport.invalid(slug, "Type some text first.")
            }
            lines = PdfInspectLayout.plainLines(text, fontSize: fontSize)
            lineCountMeta = lines.count
        }

        let data = try PdfInspectLayout.buildPdf(lines: lines, fontSize: fontSize, margin: margin)
        var metadata: [String: MetadataValue] = [:]
        if source == "html" || source == "markdown" {
            metadata["characters"] = .number(Double(lineCountMeta))
        } else {
            metadata["lines"] = .number(Double(lineCountMeta))
            if source == "docx" { metadata["paragraphs"] = .number(Double(lineCountMeta)) }
        }
        return PdfInspectSupport.pdfOutput(slug: slug, name: name, data: data, metadata: metadata, notice: notice)
    }
}
