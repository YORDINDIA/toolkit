import Foundation
import PDFKit
import CoreGraphics
import CoreText
import ImageIO

// MARK: - Shared support

enum PdfInspectSupport {
    static let maxPages = 500
    static let maxBytes = 250 * 1024 * 1024
    static let wrongCurrentMessage = "The current password is wrong. No file was produced."
    static let needsCurrentMessage = "This PDF has an open password. Enter it in Current password."
    static let invalidMessage = "This PDF could not be processed."

    static func invalid(_ slug: String, _ message: String = invalidMessage) -> EngineError {
        .invalidInput(slug: slug, message: message)
    }

    static func firstFile(_ slug: String, _ input: ToolInput, min: Int = 1) throws -> NamedBytes {
        guard input.files.count >= min else {
            throw invalid(slug, min > 1 ? "Choose at least two PDF files." : "Choose at least one PDF file.")
        }
        let f = input.files[0]
        if f.data.count > maxBytes {
            throw EngineError.tooLarge(slug: slug, message: "This file is larger than 250 MB.")
        }
        return f
    }

    static func allFiles(_ slug: String, _ input: ToolInput, min: Int = 1) throws -> [NamedBytes] {
        guard input.files.count >= min else {
            throw invalid(slug, min > 1 ? "Choose at least two PDF files." : "Choose at least one PDF file.")
        }
        for f in input.files where f.data.count > maxBytes {
            throw EngineError.tooLarge(slug: slug, message: "This file is larger than 250 MB.")
        }
        return input.files
    }

    static func looksLikePdf(_ data: Data) -> Bool {
        data.count >= 5 && data.prefix(5).elementsEqual([37, 80, 68, 70, 45]) // %PDF-
    }

    /// Opens a PDF. When locked, tries the password from `passwordKey`
    /// (default "currentPassword"); failures use the web encrypt messages.
    static func open(_ slug: String, _ data: Data, options: OptionBag, passwordKey: String = "currentPassword") throws -> PDFDocument {
        guard looksLikePdf(data) else { throw invalid(slug) }
        guard let doc = PDFDocument(data: data) else { throw invalid(slug) }
        if doc.isLocked {
            let pw = options.string(passwordKey)
            if pw.isEmpty {
                throw invalid(slug, needsCurrentMessage)
            }
            guard doc.unlock(withPassword: pw) else {
                throw invalid(slug, wrongCurrentMessage)
            }
        }
        if doc.pageCount > maxPages {
            throw EngineError.tooLarge(slug: slug, message: "This PDF has more than 500 pages.")
        }
        return doc
    }

    /// PDFKit preserves the old encryption dictionary when writing an
    /// unlocked encrypted document; rebuilding into a fresh document drops it.
    static func rebuilt(_ doc: PDFDocument) -> PDFDocument {
        let fresh = PDFDocument()
        for i in 0..<doc.pageCount {
            if let page = doc.page(at: i) { fresh.insert(page, at: fresh.pageCount) }
        }
        if let attrs = doc.documentAttributes { fresh.documentAttributes = attrs }
        return fresh
    }

    static func write(_ slug: String, _ doc: PDFDocument, options: [PDFDocumentWriteOption: Any]? = nil) throws -> Data {
        let data = options.map { doc.dataRepresentation(options: $0) } ?? doc.dataRepresentation()
        guard let data, !data.isEmpty else {
            throw EngineError.ioFailure(message: "The PDF could not be written.")
        }
        return data
    }

    static func safeName(_ name: String, _ suffix: String, ext: String = "pdf") -> String {
        let base = (name as NSString).deletingPathExtension
        let cleaned = String(base.map { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "." || $0 == "_" ? $0 : "_" })
        return "\(cleaned)-\(suffix).\(ext)"
    }

    static func pdfOutput(slug: String, name: String, data: Data, metadata: [String: MetadataValue] = [:], notice: String? = nil) -> ToolOutput {
        ToolOutput(
            preview: PreviewPayload(kind: .pdf, mime: "application/pdf"),
            files: [NamedBytes(name: name, data: data, typeIdentifier: "com.adobe.pdf")],
            metadata: metadata,
            notice: notice
        )
    }

    static func jsonEscape(_ s: String) -> String {
        var out = ""
        for sc in s.unicodeScalars {
            switch sc {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if sc.value < 0x20 { out += String(format: "\\u%04x", sc.value) } else { out.unicodeScalars.append(sc) }
            }
        }
        return out
    }

    static func humanBytes(_ n: Int) -> String {
        if n < 1024 { return "\(n) B" }
        if n < 1024 * 1024 { return String(format: "%.1f KB", Double(n) / 1024) }
        return String(format: "%.1f MB", Double(n) / (1024 * 1024))
    }

    static func parsePageList(_ raw: String, total: Int) -> [Int] {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == "all" { return Array(0..<total) }
        if trimmed == "odd" { return (0..<total).filter { $0 % 2 == 0 } }
        if trimmed == "even" { return (0..<total).filter { $0 % 2 == 1 } }
        var set = Set<Int>()
        for part in trimmed.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" }) {
            let p = String(part)
            if p.contains("-") {
                let bounds = p.split(separator: "-", omittingEmptySubsequences: false)
                let start = bounds.first.flatMap { Int($0) } ?? 1
                let end = bounds.count > 1 ? (Int(bounds[1]) ?? total) : total
                for n in max(1, start)...min(total, max(1, end)) { set.insert(n - 1) }
            } else if let n = Int(p), n >= 1, n <= total {
                set.insert(n - 1)
            }
        }
        return set.sorted()
    }
}

// MARK: - CGPDFContext PDF builder

enum PdfInspectDraw {
    /// Builds a PDF. The context is released before bytes are read back;
    /// CGPDFContext only writes the xref trailer on release.
    static func buildPdf(pageSize: (Int) -> CGSize, draw: (CGContext, Int) -> Void, pageCount: Int) throws -> Data {
        let md = NSMutableData()
        guard let consumer = CGDataConsumer(data: md) else {
            throw EngineError.ioFailure(message: "The PDF could not be written.")
        }
        var first = CGRect(origin: .zero, size: pageSize(0))
        var ctx: CGContext? = CGContext(consumer: consumer, mediaBox: &first, nil)
        var c: CGContext? = ctx
        guard c != nil else { throw EngineError.ioFailure(message: "The PDF could not be written.") }
        for i in 0..<pageCount {
            let size = pageSize(i)
            #if os(macOS)
            let mediaBox = NSValue(rect: CGRect(origin: .zero, size: size))
            #else
            let mediaBox = NSValue(cgRect: CGRect(origin: .zero, size: size))
            #endif
            let info = [kCGPDFContextMediaBox as String: mediaBox] as CFDictionary
            c!.beginPDFPage(info)
            draw(c!, i)
            c!.endPDFPage()
        }
        c = nil
        ctx = nil
        let data = md as Data
        guard PdfInspectSupport.looksLikePdf(data), !data.isEmpty else {
            throw EngineError.ioFailure(message: "The PDF could not be written.")
        }
        return data
    }

    static func drawCopiedPage(_ ctx: CGContext, _ page: PDFPage) {
        let box = page.bounds(for: .cropBox)
        ctx.saveGState()
        ctx.translateBy(x: -box.origin.x, y: -box.origin.y)
        if let doc = page.document, let ref = doc.documentRef, let cg = ref.page(at: doc.index(for: page) + 1) {
            ctx.drawPDFPage(cg)
        }
        ctx.restoreGState()
    }

    static func helvetica(_ size: CGFloat, bold: Bool = false) -> CTFont {
        CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
    }

    static func textWidth(_ text: String, font: CTFont) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        return (text as NSString).size(withAttributes: attrs).width
    }

    static func drawText(_ ctx: CGContext, _ text: String, x: CGFloat, y: CGFloat, size: CGFloat, bold: Bool = false, color: (CGFloat, CGFloat, CGFloat) = (0, 0, 0), alpha: CGFloat = 1) {
        let font = helvetica(size, bold: bold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: CGColor(red: color.0, green: color.1, blue: color.2, alpha: alpha)]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    static func asciiSafe(_ s: String) -> String {
        String(s.map { $0.isASCII && $0 != "\n" ? $0 : " " })
    }

    static func renderPagePNG(_ page: PDFPage, scale: CGFloat) -> Data? {
        let box = page.bounds(for: .cropBox)
        let w = max(1, Int(box.width * scale)), h = max(1, Int(box.height * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = rendered(page, ctx, box, scale) else { return nil }
        return pngData(image)
    }

    static func rendered(_ page: PDFPage, _ ctx: CGContext, _ box: CGRect, _ scale: CGFloat) -> CGImage? {
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: box.width * scale, height: box.height * scale))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -box.origin.x, y: -box.origin.y)
        if let doc = page.document, let ref = doc.documentRef, let cg = ref.page(at: doc.index(for: page) + 1) {
            ctx.drawPDFPage(cg)
        }
        return ctx.makeImage()
    }

    static func pngData(_ image: CGImage) -> Data? {
        let md = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(md, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return md as Data
    }

    static func imageSize(_ data: Data) -> (w: CGFloat, h: CGFloat, image: CGImage)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return (CGFloat(img.width), CGFloat(img.height), img)
    }
}

// MARK: - Inspection report

struct PdfInspectReport {
    var version: String = "not available"
    var pages: Int = 0
    var encrypted: Bool = false
    var locked: Bool = false
    var linearized: Bool = false
    var tagged: Bool = false
    var fonts: [String] = []
    var colorSpaces: [String] = []
    var annotations: Int = 0
    var images: Int = 0
    var attachments: [(name: String, data: Data?)] = []
    var pageSizes: [(page: Int, width: Double, height: Double, rotation: Int, cropBox: String)] = []
    var metadata: [String: String] = [:]
    var totalBytes: Int = 0
    var pageContentBytes: Int = 0
    var imageBytes: Int = 0
    var largestImages: [(name: String, size: Int)] = []

    var jsonText: String {
        let fontsJson = fonts.map { "\"\(PdfInspectSupport.jsonEscape($0))\"" }.joined(separator: ",")
        let csJson = colorSpaces.map { "\"\(PdfInspectSupport.jsonEscape($0))\"" }.joined(separator: ",")
        let attJson = attachments.map { "\"\(PdfInspectSupport.jsonEscape($0.name))\"" }.joined(separator: ",")
        let metaJson = metadata.keys.sorted().map { "\"\(PdfInspectSupport.jsonEscape($0))\":\"\(PdfInspectSupport.jsonEscape(metadata[$0] ?? ""))\"" }.joined(separator: ",")
        let pagesJson = pageSizes.map { "{\"page\":\($0.page),\"width\":\(Int($0.width.rounded())),\"height\":\(Int($0.height.rounded())),\"rotation\":\($0.rotation),\"cropBox\":\"\($0.cropBox)\"}" }.joined(separator: ",")
        return "{\"version\":\"\(PdfInspectSupport.jsonEscape(version))\",\"pages\":\(pages),\"encrypted\":\(encrypted),\"linearized\":\(linearized),\"tagged\":\(tagged),\"fonts\":[\(fontsJson)],\"colorSpaces\":[\(csJson)],\"annotations\":\(annotations),\"images\":\(images),\"attachments\":[\(attJson)],\"pageSizes\":[\(pagesJson)],\"metadata\":{\(metaJson)},\"totalBytes\":\(totalBytes)}"
    }
}

private final class PdfInspectEntryBox {
    var entries: [(String, CGPDFObjectRef)] = []
}

enum PdfInspectScan {
    static func dictObject(_ dict: CGPDFDictionaryRef, _ key: String) -> CGPDFObjectRef? {
        var obj: CGPDFObjectRef? = nil
        return CGPDFDictionaryGetObject(dict, key, &obj) ? obj : nil
    }

    static func objectDict(_ obj: CGPDFObjectRef) -> CGPDFDictionaryRef? {
        var dict: CGPDFDictionaryRef? = nil
        if CGPDFObjectGetValue(obj, .dictionary, &dict), let dict { return dict }
        var stream: CGPDFStreamRef? = nil
        if CGPDFObjectGetValue(obj, .stream, &stream), let stream {
            return CGPDFStreamGetDictionary(stream)
        }
        return nil
    }

    static func objectStream(_ obj: CGPDFObjectRef) -> CGPDFStreamRef? {
        var stream: CGPDFStreamRef? = nil
        if CGPDFObjectGetValue(obj, .stream, &stream) { return stream }
        return nil
    }

    static func streamData(_ stream: CGPDFStreamRef) -> Data? {
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) else { return nil }
        return data as Data
    }

    static func entries(_ dict: CGPDFDictionaryRef) -> [(String, CGPDFObjectRef)] {
        let box = PdfInspectEntryBox()
        let info = Unmanaged.passUnretained(box).toOpaque()
        CGPDFDictionaryApplyFunction(dict, { key, value, ptr in
            guard let ptr else { return }
            let b = Unmanaged<PdfInspectEntryBox>.fromOpaque(ptr).takeUnretainedValue()
            b.entries.append((String(cString: key), value))
        }, info)
        return box.entries
    }

    static func nameString(_ obj: CGPDFObjectRef) -> String? {
        var name: UnsafePointer<CChar>? = nil
        guard CGPDFObjectGetValue(obj, .name, &name), let name else { return nil }
        return String(cString: name)
    }

    static func nameValue(_ dict: CGPDFDictionaryRef, _ key: String) -> String? {
        guard let obj = dictObject(dict, key) else { return nil }
        return nameString(obj)
    }

    static func textString(_ obj: CGPDFObjectRef) -> String? {
        var data: CFData? = nil
        guard CGPDFObjectGetValue(obj, .string, &data), let cf = data else { return nil }
        let bytes = [UInt8](cf as Data)
        if bytes.count >= 2, bytes[0] == 0xFE, bytes[1] == 0xFF {
            var units = [UInt16]()
            var i = 2
            while i + 1 < bytes.count { units.append(UInt16(bytes[i]) << 8 | UInt16(bytes[i + 1])); i += 2 }
            return String(decoding: units, as: UTF16.self)
        }
        return String(bytes: bytes, encoding: .utf8) ?? bytes.map { $0 < 128 ? Character(UnicodeScalar($0)) : "?" }.map(String.init).joined()
    }

    static func byteScan(_ data: Data, pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let text = String(decoding: data, as: UTF8.self)
        let range = NSRange(text.startIndex..., in: text)
        return re.matches(in: text, range: range).compactMap { m in
            guard m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
    }

    static func inspect(doc: PDFDocument, data: Data) -> PdfInspectReport {
        var report = PdfInspectReport()
        report.pages = doc.pageCount
        report.encrypted = doc.isEncrypted
        report.locked = doc.isLocked
        report.totalBytes = data.count
        // Version from the file header first (CGPDF version can differ for rewritten files).
        if data.count >= 8, let header = String(data: data.prefix(8), encoding: .ascii),
           header.hasPrefix("%PDF-") {
            report.version = String(header.dropFirst(5))
        } else {
            report.version = "\(doc.majorVersion).\(doc.minorVersion)"
        }
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
        report.linearized = head.contains("Linearized")

        if let attrs = doc.documentAttributes {
            for (k, v) in attrs {
                report.metadata[String(describing: k)] = "\(v)"
            }
        }

        var fonts = Set<String>()
        var colorSpaces = Set<String>()
        var imageCount = 0
        var imageBytes = 0
        var largest: [(String, Int)] = []
        var contentBytes = 0

        if let cg = doc.documentRef, let catalog = cg.catalog {
            report.tagged = dictObject(catalog, "MarkInfo") != nil
            // Attachments: /Names -> /EmbeddedFiles -> /Names [name spec ...]
            if let namesObj = dictObject(catalog, "Names"), let names = objectDict(namesObj),
               let embObj = dictObject(names, "EmbeddedFiles"), let emb = objectDict(embObj),
               let arrObj = dictObject(emb, "Names") {
                var array: CGPDFArrayRef? = nil
                if CGPDFObjectGetValue(arrObj, .array, &array), let array {
                    var i = 0
                    let count = CGPDFArrayGetCount(array)
                    while i + 1 < count {
                        var nameObj: CGPDFObjectRef? = nil
                        var specObj: CGPDFObjectRef? = nil
                        CGPDFArrayGetObject(array, i, &nameObj)
                        CGPDFArrayGetObject(array, i + 1, &specObj)
                        var attName = "attachment-\(i / 2 + 1)"
                        var attData: Data? = nil
                        if let nameObj, let s = textString(nameObj) { attName = s }
                        if let specObj, let spec = objectDict(specObj) {
                            if let fObj = dictObject(spec, "UF") ?? dictObject(spec, "F"), let s = textString(fObj) { attName = s }
                            if let efObj = dictObject(spec, "EF"), let ef = objectDict(efObj),
                               let streamObj = dictObject(ef, "F") ?? dictObject(ef, "UF"),
                               let stream = objectStream(streamObj),
                               let streamData = streamData(stream) {
                                attData = streamData as Data
                            }
                        }
                        report.attachments.append((attName, attData))
                        i += 2
                    }
                }
            }
        }

        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index) else { continue }
            let media = page.bounds(for: .mediaBox)
            let crop = page.bounds(for: .cropBox)
            report.pageSizes.append((
                page: index + 1,
                width: media.width, height: media.height,
                rotation: page.rotation,
                cropBox: "\(Int(crop.origin.x.rounded())),\(Int(crop.origin.y.rounded())) \(Int(crop.width.rounded()))x\(Int(crop.height.rounded()))"
            ))
            report.annotations += page.annotations.count

            if let cg = doc.documentRef, let cgPage = cg.page(at: index + 1), let pageDict = cgPage.dictionary,
               let resObj = dictObject(pageDict, "Resources"), let res = objectDict(resObj) {
                if let fontObj = dictObject(res, "Font"), let fontDict = objectDict(fontObj) {
                    for (_, value) in entries(fontDict) {
                        if let fd = objectDict(value), let base = nameValue(fd, "BaseFont") {
                            fonts.insert(base)
                        }
                    }
                }
                if let csObj = dictObject(res, "ColorSpace"), let csDict = objectDict(csObj) {
                    for (key, value) in entries(csDict) {
                        colorSpaces.insert(nameString(value) ?? key)
                    }
                }
                if let xoObj = dictObject(res, "XObject"), let xoDict = objectDict(xoObj) {
                    for (key, value) in entries(xoDict) {
                        guard let xd = objectDict(value) else { continue }
                        if nameValue(xd, "Subtype") == "Image" {
                            imageCount += 1
                            if let cs = nameValue(xd, "ColorSpace") { colorSpaces.insert(cs) }
                            if let stream = objectStream(value), let streamData = streamData(stream) {
                                let n = streamData.count
                                imageBytes += n
                                largest.append((key, n))
                            }
                        }
                    }
                }
            }
            if let cg = doc.documentRef, let cgPage = cg.page(at: index + 1), let pageDict = cgPage.dictionary,
               let contentsObj = dictObject(pageDict, "Contents") {
                var array: CGPDFArrayRef? = nil
                if CGPDFObjectGetValue(contentsObj, .array, &array), let array {
                    for ai in 0..<CGPDFArrayGetCount(array) {
                        var item: CGPDFObjectRef? = nil
                        if CGPDFArrayGetObject(array, ai, &item), let item, let stream = objectStream(item), let contentData = streamData(stream) {
                            contentBytes += contentData.count
                        }
                    }
                } else if let stream = objectStream(contentsObj), let contentData = streamData(stream) {
                    contentBytes += contentData.count
                }
            }
        }
        report.images = imageCount
        report.imageBytes = imageBytes
        report.pageContentBytes = contentBytes
        report.largestImages = largest.sorted { $0.1 > $1.1 }.prefix(10).map { ($0.0, $0.1) }
        report.fonts = fonts.sorted()
        report.colorSpaces = colorSpaces.sorted()

        // Byte-level fallback for names in uncompressed object dictionaries.
        if report.fonts.isEmpty {
            report.fonts = Array(Set(byteScan(data, pattern: "/BaseFont\\s*/([^\\s/<>()\\[\\]{}%]+)"))).sorted()
        }
        if report.colorSpaces.isEmpty {
            let found = byteScan(data, pattern: "/ColorSpace\\s*/(Device\\w+|Cal\\w+|Lab|ICCBased|Indexed|Pattern|Separation|NChannel)")
            report.colorSpaces = Array(Set(found)).sorted()
        }
        if report.attachments.isEmpty {
            let names = byteScan(data, pattern: "/(?:UF|F)\\s*\\(([^)]+)\\)")
            // Only treat as attachments when an EmbeddedFiles tree exists in the bytes.
            if String(decoding: data, as: UTF8.self).contains("EmbeddedFiles") {
                report.attachments = names.map { ($0, nil) }
            }
        }
        return report
    }
}

// MARK: - Engines

private struct PdfInspectStaticEngine: ToolEngine {
    let slug: String
    let body: @Sendable (ToolInput) async throws -> ToolOutput
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled { throw EngineError.cancelled }
        let out = try await body(input)
        await progress.report(1, "Done")
        return out
    }
}

enum PdfInspectFactory {
    static func engine(_ slug: String, _ body: @escaping @Sendable (ToolInput) async throws -> ToolOutput) -> any ToolEngine {
        PdfInspectStaticEngine(slug: slug, body: body)
    }
}

// MARK: pdf-to-text / pdf-word-counter

enum PdfInspectText {
    static func extract(_ slug: String, _ input: ToolInput, mode: String) async throws -> ToolOutput {
        let file = try PdfInspectSupport.firstFile(slug, input)
        let doc = try PdfInspectSupport.open(slug, file.data, options: input.options)
        let total = doc.pageCount
        let selected: [Int]
        if mode == "word-counter" {
            selected = Array(0..<total)
        } else {
            selected = PdfInspectSupport.parsePageList(input.options.string("pages"), total: total)
        }
        let pages: [(Int, String)] = selected.compactMap { i in
            doc.page(at: i).map { (i + 1, $0.string ?? "") }
        }
        if mode == "word-counter" {
            return wordCounter(pages: pages)
        }
        let joiner = input.options.string("separator") == "space" ? " " : "\n\n"
        let text = pages.map { p in
            pages.count > 1 ? "--- Page \(p.0) ---\n\(p.1)" : p.1
        }.joined(separator: joiner)
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : text.split(whereSeparator: { $0.isWhitespace }).count
        let metadata: [String: MetadataValue] = [
            "pages": .number(Double(pages.count)),
            "characters": .number(Double(text.count)),
            "words": .number(Double(words)),
        ]
        var notice: String? = nil
        if pages.contains(where: { $0.1.isEmpty }) {
            notice = "Some pages have no text layer. Scanned pages require OCR, which is not available in the native app."
        }
        return ToolOutput.text(text).with(metadata: metadata, notice: notice)
    }

    static func wordCounter(pages: [(Int, String)]) -> ToolOutput {
        func wordsOf(_ t: String) -> [String] {
            let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? [] : trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }
        let perPage = pages.map { (page, text) in
            "{\"page\":\(page),\"words\":\(wordsOf(text).count),\"characters\":\(text.count)}"
        }.joined(separator: ",")
        let all = pages.map(\.1).joined(separator: " ")
        let words = wordsOf(all)
        let charsNoSpaces = all.filter { !$0.isWhitespace }.count
        let sentences = all.components(separatedBy: CharacterSet(charactersIn: ".!?")).count - 1
        let unique = Set(words.map { word in
            word.lowercased().filter { $0.isLetter || $0.isNumber }
        }).count
        let reading = max(1, Int(ceil(Double(words.count) / 200.0)))
        let json = "{\"words\":\(words.count),\"characters\":\(all.count),\"charactersNoSpaces\":\(charsNoSpaces),\"sentences\":\(max(0, sentences)),\"pages\":\(pages.count),\"readingMinutes\":\(reading),\"uniqueWords\":\(unique),\"perPage\":[\(perPage)]}"
        let text = "Words: \(words.count)\nCharacters: \(all.count)\nCharacters (no spaces): \(charsNoSpaces)\nSentences: \(max(0, sentences))\nPages: \(pages.count)\nReading time: \(reading) min\n\(json)"
        return ToolOutput(
            text: text,
            preview: PreviewPayload.text(text),
            metadata: ["words": .number(Double(words.count)), "pages": .number(Double(pages.count))]
        )
    }
}

extension ToolOutput {
    func with(metadata: [String: MetadataValue], notice: String?) -> ToolOutput {
        var copy = self
        copy.metadata = metadata
        copy.notice = notice
        return copy
    }
}
