import Foundation
import PDFKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

// MARK: - Wrapped page

/// A PDFPage that renders its content from another page (or placed pages, or a
/// raster image) and then draws one text overlay. Drawing through the source
/// page puts stamped text into the content stream, so it stays extractable
/// after writing; annotations on a fresh page would not be.
final class PdfPagesWrappedPage: PDFPage {
    var sourcePage: PDFPage?
    var placements: [(page: PDFPage, rect: CGRect)] = []
    var rasterImage: CGImage?
    var customBoundsRect: CGRect?
    var drawOffset: CGPoint = .zero
    var overlayText: String?
    var overlayFontSize: Double = 11
    var overlayBold: Bool = false
    var overlayRed: Double = 0
    var overlayGreen: Double = 0
    var overlayBlue: Double = 0
    var overlayOpacity: Double = 1
    var overlayAngleRadians: Double = 0
    var overlayOrigin: CGPoint = .zero

    override func bounds(for box: PDFDisplayBox) -> CGRect {
        if box == .mediaBox || box == .cropBox, let customBoundsRect {
            return customBoundsRect
        }
        return super.bounds(for: box)
    }

    override func draw(with box: PDFDisplayBox, to context: CGContext) {
        context.saveGState()
        if !placements.isEmpty {
            for placement in placements {
                let srcBounds = placement.page.bounds(for: .mediaBox)
                let srcW = max(1, srcBounds.width)
                let srcH = max(1, srcBounds.height)
                context.saveGState()
                context.clip(to: placement.rect)
                context.translateBy(x: placement.rect.origin.x, y: placement.rect.origin.y)
                context.scaleBy(x: placement.rect.width / srcW, y: placement.rect.height / srcH)
                context.translateBy(x: -srcBounds.origin.x, y: -srcBounds.origin.y)
                placement.page.draw(with: .mediaBox, to: context)
                context.restoreGState()
            }
        } else if let rasterImage {
            let rect = customBoundsRect ?? bounds(for: .mediaBox)
            let target = CGRect(x: 0, y: 0, width: rect.width, height: rect.height)
            context.draw(rasterImage, in: target)
        } else if let sourcePage {
            let origin = customBoundsRect?.origin ?? .zero
            context.translateBy(x: drawOffset.x - origin.x, y: drawOffset.y - origin.y)
            sourcePage.draw(with: .mediaBox, to: context)
        }
        context.restoreGState()

        guard let text = overlayText, !text.isEmpty else { return }
        let fontName = overlayBold ? "Helvetica-Bold" : "Helvetica"
        let font = CTFontCreateWithName(fontName as CFString, CGFloat(overlayFontSize), nil)
        let color = CGColor(red: CGFloat(overlayRed), green: CGFloat(overlayGreen), blue: CGFloat(overlayBlue), alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        context.saveGState()
        context.setAlpha(CGFloat(min(1, max(0, overlayOpacity))))
        context.translateBy(x: overlayOrigin.x, y: overlayOrigin.y)
        if overlayAngleRadians != 0 { context.rotate(by: CGFloat(overlayAngleRadians)) }
        // PDFKit reuses one PDF context across pages; CTLineDraw advances the
        // text matrix, which otherwise carries into the next page's stamp.
        context.textMatrix = CGAffineTransform.identity
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

// MARK: - Support

enum PdfPagesSupport {
    static let maxPages = 500
    static let maxInputBytes = 250 * 1024 * 1024

    static func invalid(_ slug: String, _ message: String) -> EngineError {
        .invalidInput(slug: slug, message: message)
    }

    static func checkCancelled() throws {
        if Task.isCancelled { throw EngineError.cancelled }
    }

    static func requireFile(_ input: ToolInput) throws -> NamedBytes {
        guard let first = input.files.first else {
            throw invalid(input.slug, "Choose at least one PDF file.")
        }
        return first
    }

    static func requireFiles(_ input: ToolInput, min count: Int = 1) throws -> [NamedBytes] {
        guard input.files.count >= count else {
            throw invalid(input.slug, "Choose at least one PDF file.")
        }
        return input.files
    }

    static func checkSize(_ file: NamedBytes, slug: String) throws {
        if file.data.count > maxInputBytes {
            throw EngineError.tooLarge(slug: slug, message: "This PDF is larger than 250 MB.")
        }
    }

    static func load(_ file: NamedBytes, slug: String, options: OptionBag) throws -> PDFDocument {
        try checkSize(file, slug: slug)
        let data = file.data
        let head = data.prefix(5)
        guard head.count == 5, String(decoding: head, as: UTF8.self) == "%PDF-" else {
            throw invalid(slug, "This PDF could not be processed.")
        }
        guard let doc = PDFDocument(data: data) else {
            throw invalid(slug, "This PDF could not be processed.")
        }
        if doc.isLocked {
            let password = options.string("password")
            let alt = options.string("userPassword")
            let candidate = !password.isEmpty ? password : alt
            guard !candidate.isEmpty, doc.unlock(withPassword: candidate) else {
                throw invalid(slug, "This PDF is password-protected.")
            }
        }
        if doc.pageCount > maxPages {
            throw EngineError.tooLarge(slug: slug, message: "This PDF has more than 500 pages.")
        }
        if doc.pageCount == 0 {
            throw invalid(slug, "This PDF could not be processed.")
        }
        return doc
    }

    static func serialize(_ doc: PDFDocument, slug: String) throws -> Data {
        guard let data = doc.dataRepresentation() else {
            throw EngineError.ioFailure(message: "Could not write the PDF.")
        }
        guard PDFDocument(data: data) != nil else {
            throw EngineError.ioFailure(message: "Could not write the PDF.")
        }
        return data
    }

    static func safeName(_ name: String, _ suffix: String, ext: String = "pdf") -> String {
        var base = name
        if let dot = base.lastIndex(of: ".") {
            base = String(base[..<dot])
        }
        let cleaned = String(base.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "." || ch == " " || ch == "-" { return ch }
            return "_"
        })
        return "\(cleaned)-\(suffix).\(ext)"
    }

    static func outputName(_ input: ToolInput, fallback: String) -> String {
        let raw = input.options.string("outputName").trimmingCharacters(in: .whitespaces)
        if raw.isEmpty { return fallback }
        return raw.lowercased().hasSuffix(".pdf") ? raw : raw + ".pdf"
    }

    static func asciiSafe(_ text: String) -> String {
        String(text.map { ch in
            let scalars = ch.unicodeScalars
            if scalars.count == 1, let s = scalars.first, s.value >= 0x20, s.value <= 0x7E { return ch }
            if ch == "\n" || ch == "\r" || ch == "\t" { return ch }
            return "?"
        })
    }

    static func parseColor(_ value: String?, fallback: (Double, Double, Double)) -> (Double, Double, Double) {
        guard let value, !value.isEmpty else { return fallback }
        var hex = value
        if hex.hasPrefix("#") { hex = String(hex.dropFirst()) }
        func nib(_ s: Substring) -> Double? { Double(Int(s, radix: 16) ?? -1) / 255.0 }
        if hex.count == 6 {
            let i1 = hex.index(hex.startIndex, offsetBy: 2)
            let i2 = hex.index(hex.startIndex, offsetBy: 4)
            let i3 = hex.index(hex.startIndex, offsetBy: 6)
            if let r = nib(hex[..<i1]), let g = nib(hex[i1..<i2]), let b = nib(hex[i2..<i3]), r >= 0, g >= 0, b >= 0 {
                return (r, g, b)
            }
        } else if hex.count == 3 {
            let chars = Array(hex)
            func dup(_ c: Character) -> Double? { Int(String([c, c]), radix: 16).map { Double($0) / 255.0 } }
            if let r = dup(chars[0]), let g = dup(chars[1]), let b = dup(chars[2]) { return (r, g, b) }
        }
        return fallback
    }

    static func textWidth(_ text: String, fontSize: Double, bold: Bool) -> Double {
        let fontName = bold ? "Helvetica-Bold" : "Helvetica"
        let font = CTFontCreateWithName(fontName as CFString, CGFloat(fontSize), nil)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        return Double(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// Mirrors web parsePageRanges: all/odd/even, "1-3,5", "8-", clamped to total.
    static func parsePageRanges(spec: String, total: Int, slug: String) throws -> [Int] {
        let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "all" {
            return Array(0..<total)
        }
        if trimmed == "odd" {
            return (0..<total).filter { $0 % 2 == 0 }
        }
        if trimmed == "even" {
            return (0..<total).filter { $0 % 2 == 1 }
        }
        var picked = Set<Int>()
        let separators = CharacterSet(charactersIn: ", \t")
        for part in trimmed.components(separatedBy: separators).filter({ !$0.isEmpty }) {
            if part.contains("-"), !part.hasPrefix("-") || part.count > 1 {
                let pieces = part.split(separator: "-", omittingEmptySubsequences: false)
                if pieces.count == 2 {
                    let startStr = pieces[0]
                    let endStr = pieces[1]
                    let startOK = startStr.isEmpty || startStr.allSatisfy({ $0.isNumber })
                    let endOK = endStr.isEmpty || endStr.allSatisfy({ $0.isNumber })
                    guard startOK, endOK else {
                        throw invalid(slug, "Invalid page range: \(part)")
                    }
                    let start = startStr.isEmpty ? 1 : Int(startStr) ?? 1
                    let end = endStr.isEmpty ? total : Int(endStr) ?? total
                    var p = max(1, start)
                    while p <= min(total, end) {
                        picked.insert(p - 1)
                        p += 1
                    }
                    continue
                }
                throw invalid(slug, "Invalid page range: \(part)")
            } else if part.allSatisfy({ $0.isNumber }), let n = Int(part) {
                if n >= 1 && n <= total { picked.insert(n - 1) }
            } else {
                throw invalid(slug, "Invalid page range: \(part)")
            }
        }
        return picked.sorted()
    }

    static func rangeSpec(_ options: OptionBag) -> String {
        if !options.string("pages").isEmpty { return options.string("pages") }
        if !options.string("ranges").isEmpty { return options.string("ranges") }
        let list = options.list("pages")
        if !list.isEmpty { return list.joined(separator: ",") }
        let rangesList = options.list("ranges")
        if !rangesList.isEmpty { return rangesList.joined(separator: ",") }
        return ""
    }

    static func hasRangeSpec(_ options: OptionBag) -> Bool {
        !options.string("pages").isEmpty || !options.string("ranges").isEmpty
            || !options.list("pages").isEmpty || !options.list("ranges").isEmpty
    }

    static func copyPages(src: PDFDocument, indices: [Int]) throws -> PDFDocument {
        let out = PDFDocument()
        for idx in indices {
            try checkCancelled()
            guard let page = src.page(at: idx) else { continue }
            out.insert(page, at: out.pageCount)
        }
        return out
    }

    static func wrappedPages(src: PDFDocument, indices: [Int]) throws -> PDFDocument {
        let out = PDFDocument()
        for idx in indices {
            try checkCancelled()
            guard let srcPage = src.page(at: idx) else { continue }
            let wrapped = PdfPagesWrappedPage()
            wrapped.sourcePage = srcPage
            let bounds = srcPage.bounds(for: .mediaBox)
            wrapped.customBoundsRect = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
            out.insert(wrapped, at: out.pageCount)
        }
        return out
    }

    static func pageSize(_ page: PDFPage) -> CGSize {
        let swapped = page.rotation % 180 == 90
        let box = page.bounds(for: .mediaBox)
        return swapped ? CGSize(width: box.height, height: box.width) : box.size
    }

    static func pdfOutput(data: Data, name: String, metadata: [String: MetadataValue] = [:], notice: String? = nil) -> ToolOutput {
        let file = NamedBytes(name: name, data: data, typeIdentifier: "com.adobe.pdf")
        let preview = PreviewPayload(kind: .pdf, data: data, mime: "application/pdf")
        return ToolOutput(preview: preview, files: [file], metadata: metadata, notice: notice)
    }

    static func escapeHTML(_ s: String) -> String {
        var out = ""
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(ch)
            }
        }
        return out
    }

    // MARK: Rendering

    static func renderPage(_ page: PDFPage, scale: Double) throws -> CGImage {
        let box = page.bounds(for: .mediaBox)
        let width = max(1, Int((box.width * CGFloat(scale)).rounded()))
        let height = max(1, Int((box.height * CGFloat(scale)).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw EngineError.ioFailure(message: "Could not render the page.")
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.saveGState()
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        ctx.translateBy(x: -box.origin.x, y: -box.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()
        guard let image = ctx.makeImage() else {
            throw EngineError.ioFailure(message: "Could not render the page.")
        }
        return image
    }

    static func encodeImage(_ image: CGImage, format: String, quality: Double, slug: String) throws -> Data {
        let data = NSMutableData()
        let typeId: CFString
        var props: [CFString: Any]?
        if format == "jpeg" || format == "jpg" {
            typeId = UTType.jpeg.identifier as CFString
            props = [kCGImageDestinationLossyCompressionQuality: min(1, max(0.05, quality))]
        } else {
            typeId = UTType.png.identifier as CFString
        }
        guard let dest = CGImageDestinationCreateWithData(data, typeId, 1, nil) else {
            throw EngineError.ioFailure(message: "Could not encode the image.")
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary?)
        guard CGImageDestinationFinalize(dest) else {
            throw EngineError.ioFailure(message: "Could not encode the image.")
        }
        _ = slug
        return Data(data)
    }

    static func isBlankPage(_ page: PDFPage) -> Bool {
        let text = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return false }
        // Image-only pages have no text layer: sample a small render for ink.
        // Use an explicit row stride; CGImage data pads rows, which would
        // otherwise misalign the sample grid and count padding as ink.
        let box = page.bounds(for: .mediaBox)
        let width = 100
        let height = max(1, Int(Double(width) * Double(box.height) / max(1, Double(box.width))))
        var buffer = [UInt8](repeating: 255, count: width * height * 4)
        var ink = 0
        var sampled = 0
        buffer.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.saveGState()
            let scale = CGFloat(width) / CGFloat(max(1, box.width))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.origin.x, y: -box.origin.y)
            page.draw(with: .mediaBox, to: ctx)
            ctx.restoreGState()
            var pixel = 0
            while pixel < width * height {
                let offset = pixel * 4
                sampled += 1
                if raw[offset] < 245 || raw[offset + 1] < 245 || raw[offset + 2] < 245 { ink += 1 }
                pixel += 7
            }
        }
        if sampled == 0 { return true }
        return Double(ink) / Double(sampled) < 0.005
    }

    static func todayString() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = TimeZone(identifier: "UTC")
        return fmt.string(from: Date())
    }
}
