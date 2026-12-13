import Foundation
import PDFKit
import CoreGraphics
import ImageIO

/// One engine per slug; behaviour mirrors the web pdf-* modules.
struct PdfPagesEngine: ToolEngine {
    let slug: String

    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let out = try PdfPagesOps.run(slug: slug, input: input)
        await progress.report(1, "Done")
        return out
    }
}

enum PdfPagesOps {
    static func run(slug: String, input: ToolInput) throws -> ToolOutput {
        switch slug {
        case "pdf-add-date": return try stamp(input, kind: "date")
        case "pdf-bates": return try stamp(input, kind: "bates")
        case "pdf-header-footer": return try stamp(input, kind: "headerFooter")
        case "pdf-page-numbers": return try stamp(input, kind: "pageNumbers")
        case "pdf-watermark": return try stamp(input, kind: "watermark")
        case "pdf-compress": return try compress(input)
        case "pdf-merge": return try merge(input, modeOverride: nil)
        case "pdf-booklet": return try merge(input, modeOverride: "booklet")
        case "pdf-interleave": return try merge(input, modeOverride: "interleave")
        case "pdf-n-up": return try merge(input, modeOverride: "n-up")
        case "pdf-presentation": return try presentation(input)
        case "pdf-crop": return try resizeOp(input, op: "crop")
        case "pdf-margins": return try resizeOp(input, op: "margins")
        case "pdf-resize": return try resizeOp(input, op: "resize")
        case "pdf-delete-pages": return try selectPages(input, mode: "delete")
        case "pdf-delete-blank": return try deleteBlank(input)
        case "pdf-extract": return try selectPages(input, mode: "extract")
        case "pdf-extract-odd-even": return try selectPages(input, mode: "odd-even")
        case "pdf-duplicate": return try transform(input, op: "duplicate")
        case "pdf-rotate": return try transform(input, op: "rotate")
        case "pdf-reverse": return try transform(input, op: "reverse")
        case "pdf-reorder": return try reorder(input)
        case "pdf-split": return try split(input)
        case "pdf-flatten": return try flatten(input)
        case "pdf-organizer": return try organizer(input)
        case "pdf-images": return try renderImages(input, formatOverride: "png")
        case "pdf-to-images": return try renderImages(input, formatOverride: nil)
        case "pdf-to-jpg": return try renderImages(input, formatOverride: "jpeg")
        case "pdf-to-png": return try renderImages(input, formatOverride: "png")
        case "pdf-to-webp": return try renderImages(input, formatOverride: "webp")
        case "pdf-screenshot": return try screenshot(input)
        case "pdf-to-html": return try toHTML(input)
        default:
            throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
        }
    }

    // MARK: Stamp ops (pdf-annotate family)

    static func stamp(_ input: ToolInput, kind: String) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let out = PDFDocument()
        let total = src.pageCount
        for i in 0..<total {
            try PdfPagesSupport.checkCancelled()
            guard let srcPage = src.page(at: i) else { continue }
            let wrapped = PdfPagesWrappedPage()
            wrapped.sourcePage = srcPage
            let size = PdfPagesSupport.pageSize(srcPage)
            let box = srcPage.bounds(for: .mediaBox)
            wrapped.customBoundsRect = CGRect(x: 0, y: 0, width: box.width, height: box.height)
            configureStamp(wrapped, kind: kind, input: input, fileName: file.name, pageIndex: i, total: total, pageSize: size)
            out.insert(wrapped, at: out.pageCount)
        }
        let suffix: String
        switch kind {
        case "date": suffix = "dated"
        case "bates": suffix = "bates"
        case "headerFooter": suffix = "headed"
        case "pageNumbers": suffix = "numbered"
        default: suffix = "watermarked"
        }
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        return PdfPagesSupport.pdfOutput(
            data: data,
            name: PdfPagesSupport.safeName(file.name, suffix),
            metadata: ["pages": .number(Double(total))]
        )
    }

    static func positionOrigin(position: String, pageW: Double, pageH: Double, textW: Double, fontSize: Double, margin: Double) -> CGPoint {
        switch position {
        case "top-left": return CGPoint(x: margin, y: pageH - margin - fontSize)
        case "top-right": return CGPoint(x: pageW - margin - textW, y: pageH - margin - fontSize)
        case "bottom-left": return CGPoint(x: margin, y: margin)
        case "bottom-right": return CGPoint(x: pageW - margin - textW, y: margin)
        case "top-center": return CGPoint(x: (pageW - textW) / 2, y: pageH - margin - fontSize)
        case "center": return CGPoint(x: (pageW - textW) / 2, y: (pageH - fontSize) / 2)
        default: return CGPoint(x: (pageW - textW) / 2, y: margin) // bottom-center
        }
    }

    static func configureStamp(_ wrapped: PdfPagesWrappedPage, kind: String, input: ToolInput, fileName: String, pageIndex: Int, total: Int, pageSize: CGSize) {
        let o = input.options
        let pageW = Double(pageSize.width)
        let pageH = Double(pageSize.height)
        func setText(_ text: String, fontSize: Double, bold: Bool, colorValue: String?, fallback: (Double, Double, Double), origin: CGPoint, angle: Double = 0, opacity: Double = 1) {
            let c = PdfPagesSupport.parseColor(colorValue, fallback: fallback)
            wrapped.overlayText = PdfPagesSupport.asciiSafe(text)
            wrapped.overlayFontSize = fontSize
            wrapped.overlayBold = bold
            wrapped.overlayRed = c.0
            wrapped.overlayGreen = c.1
            wrapped.overlayBlue = c.2
            wrapped.overlayOpacity = opacity
            wrapped.overlayAngleRadians = angle
            wrapped.overlayOrigin = origin
        }
        func colorOpt(_ key: String) -> String? {
            let v = o.string(key)
            return v.isEmpty ? nil : v
        }

        switch kind {
        case "watermark":
            let text = o.string("text", default: "WATERMARK")
            let fontSize = o.double("fontSize", default: 48)
            let opacity = min(1, max(0.02, o.double("opacity", default: 0.2)))
            let angle = o.double("angle", default: 45) * Double.pi / 180
            let w = PdfPagesSupport.textWidth(PdfPagesSupport.asciiSafe(text), fontSize: fontSize, bold: true)
            let origin = CGPoint(x: (pageW - w) / 2, y: pageH / 2)
            setText(text, fontSize: fontSize, bold: true, colorValue: colorOpt("color"), fallback: (0.5, 0.5, 0.5), origin: origin, angle: angle, opacity: opacity)
        case "pageNumbers":
            let start = Int(o.double("start", default: 1))
            let format = o.string("format", default: "1")
            let margin = o.double("margin", default: 30)
            let size = o.double("fontSize", default: 11)
            let position = o.string("position", default: "bottom-center")
            let num = start + pageIndex
            let label: String
            if format == "Page 1 of N" {
                label = "Page \(num) of \(total)"
            } else if format == "- 1 -" {
                label = "- \(num) -"
            } else {
                label = String(num)
            }
            let w = PdfPagesSupport.textWidth(label, fontSize: size, bold: false)
            let origin = positionOrigin(position: position, pageW: pageW, pageH: pageH, textW: w, fontSize: size, margin: margin)
            setText(label, fontSize: size, bold: false, colorValue: colorOpt("color"), fallback: (0, 0, 0), origin: origin)
        case "bates":
            let prefix = o.string("prefix", default: "BATES-")
            let digits = max(3, min(12, Int(o.double("digits", default: 6))))
            let start = max(0, Int(o.double("start", default: 1)))
            let margin = o.double("margin", default: 30)
            let size = o.double("fontSize", default: 10)
            let position = o.string("position", default: "bottom-right")
            let numStr = String(start + pageIndex)
            let padded = String(repeating: "0", count: max(0, digits - numStr.count)) + numStr
            let label = "\(prefix)\(padded)"
            let w = PdfPagesSupport.textWidth(PdfPagesSupport.asciiSafe(label), fontSize: size, bold: true)
            let origin = positionOrigin(position: position, pageW: pageW, pageH: pageH, textW: w, fontSize: size, margin: margin)
            setText(label, fontSize: size, bold: true, colorValue: colorOpt("color"), fallback: (0, 0, 0), origin: origin)
        case "date":
            let dateStr = o.string("date", default: PdfPagesSupport.todayString())
            // OptionsBag.string returns "" when key absent, but default above only applies to numbers.
            let textOpt = o.string("text")
            let text = !textOpt.isEmpty ? textOpt : (!o.string("date").isEmpty ? o.string("date") : PdfPagesSupport.todayString())
            _ = dateStr
            let size = o.int("fontSize", default: 11) == 0 ? 11 : Double(o.int("fontSize", default: 11))
            let w = PdfPagesSupport.textWidth(PdfPagesSupport.asciiSafe(text), fontSize: size, bold: false)
            let origin = positionOrigin(position: "top-left", pageW: pageW, pageH: pageH, textW: w, fontSize: size, margin: 28)
            setText(text, fontSize: size, bold: false, colorValue: colorOpt("color"), fallback: (0, 0, 0), origin: origin)
        default: // headerFooter
            let header = o.string("header")
            let footer = o.string("footer")
            let margin = o.double("margin", default: 28)
            let size = o.double("fontSize", default: 9)
            let name = o.string("fileName", default: fileName)
            let dateStr = o.string("date").isEmpty ? PdfPagesSupport.todayString() : o.string("date")
            var topParts = [header]
            if o.bool("includeName") { topParts.append(name) }
            if o.bool("includeDate") { topParts.append(dateStr) }
            topParts = topParts.filter { !$0.isEmpty }
            var bottomParts = [footer]
            if o.bool("includePage") { bottomParts.append("\(pageIndex + 1) / \(total)") }
            bottomParts = bottomParts.filter { !$0.isEmpty }
            let text = !topParts.isEmpty ? topParts.joined(separator: "   ·   ") : bottomParts.joined(separator: "   ·   ")
            let isTop = !topParts.isEmpty
            let w = PdfPagesSupport.textWidth(PdfPagesSupport.asciiSafe(text), fontSize: size, bold: false)
            let origin: CGPoint
            if isTop {
                origin = CGPoint(x: margin, y: pageH - margin - size)
            } else {
                origin = CGPoint(x: margin, y: margin)
            }
            _ = w
            setText(text, fontSize: size, bold: false, colorValue: colorOpt("color"), fallback: (0, 0, 0), origin: origin)
        }
    }

    // MARK: Compress

    static func compress(_ input: ToolInput) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let mode = input.options.string("mode", default: "structure")
        let out: PDFDocument
        var notice: String
        if mode == "rasterize" {
            out = try rasterized(src, dpi: input.options.double("dpi", default: 110), quality: input.options.double("quality", default: 0.72), slug: slug)
            notice = "Raster compression removes the text layer, links and form fields. It cannot be undone."
        } else {
            out = try PdfPagesSupport.wrappedPages(src: src, indices: Array(0..<src.pageCount))
            notice = "Structure-only compression removes object overhead. Large embedded images are unchanged; choose Raster compression to reduce them."
        }
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        let percent = file.data.count > 0 ? Int(round((1 - Double(data.count) / Double(file.data.count)) * 100)) : 0
        return PdfPagesSupport.pdfOutput(
            data: data,
            name: PdfPagesSupport.safeName(file.name, "compressed"),
            metadata: [
                "originalBytes": .number(Double(file.data.count)),
                "outputBytes": .number(Double(data.count)),
                "percent": .number(Double(percent)),
                "pages": .number(Double(src.pageCount)),
                "mode": .string(mode),
            ],
            notice: notice
        )
    }

    static func rasterized(_ src: PDFDocument, dpi: Double, quality: Double, slug: String) throws -> PDFDocument {
        let out = PDFDocument()
        let scale = dpi / 72
        for i in 0..<src.pageCount {
            try PdfPagesSupport.checkCancelled()
            guard let page = src.page(at: i) else { continue }
            let image = try PdfPagesSupport.renderPage(page, scale: scale)
            _ = try PdfPagesSupport.encodeImage(image, format: "jpeg", quality: quality, slug: slug)
            let wrapped = PdfPagesWrappedPage()
            wrapped.rasterImage = image
            let box = page.bounds(for: .mediaBox)
            wrapped.customBoundsRect = CGRect(x: 0, y: 0, width: box.width, height: box.height)
            out.insert(wrapped, at: out.pageCount)
        }
        return out
    }

    // MARK: Merge family

    static func merge(_ input: ToolInput, modeOverride: String?) throws -> ToolOutput {
        let slug = input.slug
        let mode = modeOverride ?? (input.options.string("mode").isEmpty ? "merge" : input.options.string("mode"))
        if mode == "n-up" || mode == "booklet" {
            return try mosaic(input, op: mode)
        }
        if mode == "interleave" {
            return try mosaic(input, op: "interleave")
        }
        let files = try PdfPagesSupport.requireFiles(input)
        let out = PDFDocument()
        for file in files {
            try PdfPagesSupport.checkCancelled()
            let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
            for i in 0..<src.pageCount {
                guard let page = src.page(at: i) else { continue }
                out.insert(page, at: out.pageCount)
            }
        }
        if out.pageCount > PdfPagesSupport.maxPages {
            throw EngineError.tooLarge(slug: slug, message: "This PDF has more than 500 pages.")
        }
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        let name = PdfPagesSupport.outputName(input, fallback: "merged.pdf")
        return PdfPagesSupport.pdfOutput(
            data: data, name: name,
            metadata: ["pages": .number(Double(out.pageCount)), "sources": .number(Double(files.count))]
        )
    }

    static func arrangeBooklet(_ indices: [Int]) -> [Int] {
        let n = Int(ceil(Double(indices.count) / 4)) * 4
        var out: [Int] = []
        var i = 0
        while i < n / 2 {
            let candidates = [i, i + 1, n - i - 2, n - i - 1]
            for c in candidates where c >= 0 && c < indices.count {
                out.append(indices[c])
            }
            i += 2
        }
        return out
    }

    static func mosaic(_ input: ToolInput, op: String) throws -> ToolOutput {
        let slug = input.slug
        let minFiles = op == "interleave" ? 2 : 1
        let files = try PdfPagesSupport.requireFiles(input, min: minFiles)
        let first = try PdfPagesSupport.load(files[0], slug: slug, options: input.options)
        let out = PDFDocument()

        if op == "interleave" {
            let second = try PdfPagesSupport.load(files[1], slug: slug, options: input.options)
            let backFirst = input.options.bool("backFirst")
            let pairs = max(first.pageCount, second.pageCount)
            for i in 0..<pairs {
                try PdfPagesSupport.checkCancelled()
                if backFirst, let b = second.page(at: i) { out.insert(b, at: out.pageCount) }
                if let a = first.page(at: i) { out.insert(a, at: out.pageCount) }
                if !backFirst, let b = second.page(at: i) { out.insert(b, at: out.pageCount) }
            }
        } else {
            let perSheet = op == "n-up" ? max(2, Int(input.options.double("perSheet", default: 4))) : 2
            let allIndices = Array(0..<first.pageCount)
            let ordered = op == "booklet" ? arrangeBooklet(allIndices) : allIndices
            var start = 0
            while start < ordered.count {
                try PdfPagesSupport.checkCancelled()
                let group = Array(ordered[start..<min(ordered.count, start + perSheet)])
                guard let firstPage = group.first.flatMap({ first.page(at: $0) }) else { break }
                let cell = PdfPagesSupport.pageSize(firstPage)
                let cols = Int(ceil(sqrt(Double(perSheet))))
                let rows = Int(ceil(Double(perSheet) / Double(cols)))
                let sheet = PdfPagesWrappedPage()
                let sheetRect = CGRect(x: 0, y: 0, width: cell.width * CGFloat(cols), height: cell.height * CGFloat(rows))
                sheet.customBoundsRect = sheetRect
                for (j, idx) in group.enumerated() {
                    guard let page = first.page(at: idx) else { continue }
                    let col = j % cols
                    let row = rows - 1 - j / cols
                    let rect = CGRect(x: CGFloat(col) * cell.width, y: CGFloat(row) * cell.height, width: cell.width, height: cell.height)
                    sheet.placements.append((page: page, rect: rect))
                }
                out.insert(sheet, at: out.pageCount)
                start += perSheet
            }
        }
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        let suffix = op == "n-up" ? "n-up" : (op == "booklet" ? "booklet" : "interleaved")
        let name = PdfPagesSupport.outputName(input, fallback: PdfPagesSupport.safeName(files[0].name, suffix))
        return PdfPagesSupport.pdfOutput(data: data, name: name, metadata: ["pages": .number(Double(out.pageCount))])
    }

    // MARK: Presentation

    static func presentation(_ input: ToolInput) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let dpi = input.options.double("dpi") == 0 ? 120 : input.options.double("dpi")
        let titleOpt = input.options.string("title")
        let title = titleOpt.isEmpty ? String(file.name.dropLast(file.name.lowercased().hasSuffix(".pdf") ? 4 : 0)) : titleOpt
        var slides: [String] = []
        for i in 0..<src.pageCount {
            try PdfPagesSupport.checkCancelled()
            guard let page = src.page(at: i) else { continue }
            let image = try PdfPagesSupport.renderPage(page, scale: dpi / 72)
            let jpeg = try PdfPagesSupport.encodeImage(image, format: "jpeg", quality: 0.85, slug: slug)
            slides.append("data:image/jpeg;base64," + jpeg.base64EncodedString())
        }
        let escTitle = PdfPagesSupport.escapeHTML(title)
        let slideDivs = slides.enumerated().map { idx, src64 in
            "<div class=\"slide\(idx == 0 ? " on" : "")\" data-i=\"\(idx)\"><img src=\"\(src64)\" alt=\"Page \(idx + 1)\"></div>"
        }.joined(separator: "\n")
        let html = """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(escTitle)</title>
        <style>
        :root{color-scheme:dark}body{margin:0;background:#0b0d10;color:#fff;font-family:system-ui,sans-serif;overflow:hidden}
        .slide{position:absolute;inset:0;display:none;place-items:center}.slide.on{display:grid}
        img{max-width:100vw;max-height:100vh;object-fit:contain}
        .bar{position:fixed;bottom:12px;left:16px;font-size:13px;opacity:.7;z-index:2}
        button{position:fixed;top:12px;right:16px;background:#222;color:#fff;border:1px solid #555;border-radius:6px;padding:6px 10px;cursor:pointer;z-index:2}
        </style></head><body>
        \(slideDivs)
        <div class="bar" id="bar">1 / \(slides.count)</div><button id="fs">Full screen</button>
        <script>
        const s=[...document.querySelectorAll('.slide')];let i=0;
        function go(n){i=(n+s.length)%s.length;s.forEach((x,k)=>x.classList.toggle('on',k===i));document.getElementById('bar').textContent=(i+1)+' / '+s.length}
        addEventListener('keydown',e=>{if(e.key==='ArrowRight'||e.key===' '||e.key==='PageDown')go(i+1);if(e.key==='ArrowLeft'||e.key==='PageUp')go(i-1);if(e.key==='Home')go(0);if(e.key==='End')go(s.length-1)});
        document.getElementById('fs').onclick=()=>document.documentElement.requestFullscreen?.();
        </script></body></html>
        """
        let baseName = title
        let outFile = NamedBytes(name: "\(baseName)-slideshow.html", data: Data(html.utf8), typeIdentifier: "public.html")
        let preview = PreviewPayload(kind: .html, html: html, data: Data(html.utf8), mime: "text/html", caption: "\(slides.count) slides")
        return ToolOutput(preview: preview, files: [outFile], metadata: ["slides": .number(Double(slides.count))], notice: "The slideshow is a self-contained HTML file. Images are embedded; no network is used.")
    }

    // MARK: Select / delete / extract

    static func selectPages(_ input: ToolInput, mode: String) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let total = src.pageCount
        let keep: [Int]
        if mode == "odd-even" {
            let which = input.options.string("which", default: "odd")
            if which == "even" {
                keep = (0..<total).filter { $0 % 2 == 1 }
            } else {
                keep = (0..<total).filter { $0 % 2 == 0 }
            }
        } else {
            keep = try PdfPagesSupport.parsePageRanges(spec: PdfPagesSupport.rangeSpec(input.options), total: total, slug: slug)
        }
        let final: [Int]
        if mode == "delete" {
            let remove = Set(keep)
            final = (0..<total).filter { !remove.contains($0) }
        } else {
            final = keep
        }
        guard !final.isEmpty else {
            throw PdfPagesSupport.invalid(slug, "No pages selected.")
        }
        let out = try PdfPagesSupport.copyPages(src: src, indices: final)
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        let suffix = mode == "delete" ? "edited" : "pages"
        return PdfPagesSupport.pdfOutput(
            data: data,
            name: PdfPagesSupport.safeName(file.name, suffix),
            metadata: ["originalPages": .number(Double(total)), "outputPages": .number(Double(final.count))]
        )
    }

    static func deleteBlank(_ input: ToolInput) throws -> ToolOutput {
        // Web routes this slug to range-delete. With no range given, delete
        // pages with neither text nor visible ink.
        if PdfPagesSupport.hasRangeSpec(input.options) {
            return try selectPages(input, mode: "delete")
        }
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        var keep: [Int] = []
        for i in 0..<src.pageCount {
            try PdfPagesSupport.checkCancelled()
            guard let page = src.page(at: i) else { continue }
            if !PdfPagesSupport.isBlankPage(page) { keep.append(i) }
        }
        guard !keep.isEmpty else {
            throw PdfPagesSupport.invalid(slug, "No pages selected.")
        }
        let out = try PdfPagesSupport.copyPages(src: src, indices: keep)
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        return PdfPagesSupport.pdfOutput(
            data: data,
            name: PdfPagesSupport.safeName(file.name, "edited"),
            metadata: ["originalPages": .number(Double(src.pageCount)), "outputPages": .number(Double(keep.count))]
        )
    }

    // MARK: Transform (rotate / duplicate / reverse)

    static func selectedForTransform(_ input: ToolInput, total: Int, slug: String) throws -> Set<Int> {
        let spec = input.options.string("pages")
        if spec.isEmpty || spec == "all" {
            return Set(0..<total)
        }
        return Set(try PdfPagesSupport.parsePageRanges(spec: spec, total: total, slug: slug))
    }

    static func transform(_ input: ToolInput, op: String) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let total = src.pageCount
        let selected = try selectedForTransform(input, total: total, slug: slug)
        let targets = op == "reverse" ? Array((0..<total).reversed()) : Array(0..<total)
        let out = PDFDocument()
        let degrees = input.options.double("degrees", default: 90)
        for idx in targets {
            try PdfPagesSupport.checkCancelled()
            guard let page = src.page(at: idx) else { continue }
            if op == "duplicate" {
                // Inserting the same PDFPage twice does not duplicate it;
                // the copy is a wrapped page rendering the same content.
                for copyIndex in 0..<2 {
                    if copyIndex == 1 && !selected.contains(idx) { break }
                    let wrapped = PdfPagesWrappedPage()
                    wrapped.sourcePage = page
                    let box = page.bounds(for: .mediaBox)
                    wrapped.customBoundsRect = CGRect(x: 0, y: 0, width: box.width, height: box.height)
                    out.insert(wrapped, at: out.pageCount)
                }
            } else {
                out.insert(page, at: out.pageCount)
                if op == "rotate" && selected.contains(idx) {
                    let current = Double(page.rotation)
                    let normalized = ((current + degrees).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
                    page.rotation = Int(normalized)
                }
            }
        }
        let suffix = op == "rotate" ? "rotated" : (op == "duplicate" ? "duplicated" : "reversed")
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        return PdfPagesSupport.pdfOutput(
            data: data,
            name: PdfPagesSupport.safeName(file.name, suffix),
            metadata: ["pages": .number(Double(out.pageCount))]
        )
    }

    // MARK: Reorder / split

    static func reorder(_ input: ToolInput) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let total = src.pageCount
        var order: [Int]
        let raw = input.options.string("order")
        if !raw.trimmingCharacters(in: .whitespaces).isEmpty {
            var parsed: [Int] = []
            for token in raw.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
                guard let n = Int(token), n >= 1, n <= total else {
                    throw PdfPagesSupport.invalid(slug, "Invalid page number: \(token)")
                }
                parsed.append(n - 1)
            }
            order = parsed
        } else if !input.options.list("order").isEmpty {
            order = []
            for token in input.options.list("order") {
                guard let n = Int(token), n >= 1, n <= total else {
                    throw PdfPagesSupport.invalid(slug, "Invalid page number: \(token)")
                }
                order.append(n - 1)
            }
        } else {
            let fromOpt = input.options.double("from")
            let toOpt = input.options.double("to")
            let from = Int(min(max(0, (fromOpt == 0 ? 1 : fromOpt) - 1), Double(total - 1)))
            let to = Int(min(max(0, (toOpt == 0 ? Double(total) : toOpt) - 1), Double(total - 1)))
            order = Array(0..<total)
            let moved = order.remove(at: from)
            order.insert(moved, at: to)
        }
        guard order.count == total, Set(order).count == total else {
            throw PdfPagesSupport.invalid(slug, "Order must list every page exactly once.")
        }
        let out = try PdfPagesSupport.copyPages(src: src, indices: order)
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        return PdfPagesSupport.pdfOutput(data: data, name: PdfPagesSupport.safeName(file.name, "reordered"), metadata: ["pages": .number(Double(total))])
    }

    static func split(_ input: ToolInput) throws -> ToolOutput {
        let slug = input.slug
        // pdf-split slug honours mode like web pdf-split.ts; "split"/"" fall through to ranges.
        let dispatchMode = input.options.string("mode")
        if dispatchMode == "extract" { return try selectPages(input, mode: "extract") }
        if dispatchMode == "delete-pages" || dispatchMode == "delete-blank" { return try selectPages(input, mode: "delete") }
        if dispatchMode == "extract-odd-even" { return try selectPages(input, mode: "odd-even") }
        if dispatchMode == "reorder" { return try reorder(input) }
        if dispatchMode == "rotate" { return try transform(input, op: "rotate") }
        if dispatchMode == "duplicate" { return try transform(input, op: "duplicate") }
        if dispatchMode == "reverse" { return try transform(input, op: "reverse") }
        if dispatchMode == "crop" { return try resizeOp(input, op: "crop") }
        if dispatchMode == "resize" { return try resizeOp(input, op: "resize") }
        if dispatchMode == "margins" { return try resizeOp(input, op: "margins") }

        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let total = src.pageCount
        var groups: [[Int]] = []
        if dispatchMode == "each" {
            groups = (0..<total).map { [$0] }
        } else if dispatchMode == "every-n" {
            let n = max(1, Int(input.options.double("pagesPerFile", default: 1)))
            var i = 0
            while i < total {
                groups.append(Array(i..<min(n, total - i) + i))
                i += n
            }
        } else {
            let ranges = try PdfPagesSupport.parsePageRanges(spec: PdfPagesSupport.rangeSpec(input.options), total: total, slug: slug)
            guard !ranges.isEmpty else {
                throw PdfPagesSupport.invalid(slug, "No pages selected.")
            }
            if input.options.bool("oneFilePerRange") {
                groups = ranges.map { [$0] }
            } else {
                groups = [ranges]
            }
        }
        var files: [NamedBytes] = []
        for (gi, group) in groups.enumerated() {
            try PdfPagesSupport.checkCancelled()
            let doc = try PdfPagesSupport.copyPages(src: src, indices: group)
            let data = try PdfPagesSupport.serialize(doc, slug: slug)
            files.append(NamedBytes(name: PdfPagesSupport.safeName(file.name, "part-\(gi + 1)"), data: data, typeIdentifier: "com.adobe.pdf"))
        }
        let preview = PreviewPayload(kind: .pdf, data: files.first?.data, mime: "application/pdf")
        let notice = files.count > 1 ? "Multiple pages were produced; download as separate files or ZIP." : nil
        return ToolOutput(preview: preview, files: files, metadata: ["parts": .number(Double(files.count)), "pages": .number(Double(total))], notice: notice)
    }

    // MARK: Resize family (crop / resize / margins)

    static func resizeOp(_ input: ToolInput, op: String) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let o = input.options
        let presets: [String: (Double, Double)] = [
            "A4": (595.28, 841.89), "Letter": (612, 792), "A3": (841.89, 1190.55),
            "A5": (419.53, 595.28), "Legal": (612, 1008),
        ]
        let out = PDFDocument()
        for i in 0..<src.pageCount {
            try PdfPagesSupport.checkCancelled()
            guard let srcPage = src.page(at: i) else { continue }
            let wrapped = PdfPagesWrappedPage()
            wrapped.sourcePage = srcPage
            let box = srcPage.bounds(for: .mediaBox)
            let w = Double(box.width)
            let h = Double(box.height)
            if op == "crop" {
                let left = o.double("left")
                let right = o.double("right")
                let top = o.double("top")
                let bottom = o.double("bottom")
                let cropW = max(1, w - left - right)
                let cropH = max(1, h - top - bottom)
                wrapped.customBoundsRect = CGRect(x: left, y: bottom, width: cropW, height: cropH)
            } else if op == "resize" {
                let paper = o.string("paper").isEmpty ? "A4" : o.string("paper")
                let target = presets[paper] ?? presets["A4"]!
                let landscape = o.bool("landscape")
                let tw = landscape ? target.1 : target.0
                let th = landscape ? target.0 : target.1
                wrapped.customBoundsRect = CGRect(x: 0, y: 0, width: tw, height: th)
            } else { // margins
                let m = o.double("margin", default: 36)
                wrapped.customBoundsRect = CGRect(x: 0, y: 0, width: w + m * 2, height: h + m * 2)
                wrapped.drawOffset = CGPoint(x: m, y: m)
            }
            out.insert(wrapped, at: out.pageCount)
        }
        let suffix = op == "crop" ? "cropped" : (op == "resize" ? "resized" : "margins")
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        return PdfPagesSupport.pdfOutput(data: data, name: PdfPagesSupport.safeName(file.name, suffix), metadata: ["pages": .number(Double(src.pageCount))])
    }

    // MARK: Studio family

    static func flatten(_ input: ToolInput) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        var fields = 0
        for i in 0..<src.pageCount {
            guard let page = src.page(at: i) else { continue }
            for annotation in page.annotations where annotation.type == "Widget" {
                fields += 1
            }
        }
        // Wrapped pages render source annotations as content and carry none forward.
        let out = try PdfPagesSupport.wrappedPages(src: src, indices: Array(0..<src.pageCount))
        let data = try PdfPagesSupport.serialize(out, slug: slug)
        let notice = fields > 0 ? "Filled form values are now fixed page content." : "This PDF has no AcroForm fields to flatten."
        return PdfPagesSupport.pdfOutput(
            data: data,
            name: PdfPagesSupport.safeName(file.name, "flat"),
            metadata: ["fields": .number(Double(fields)), "pages": .number(Double(src.pageCount))],
            notice: notice
        )
    }

    static func organizer(_ input: ToolInput) throws -> ToolOutput {
        let sub = input.options.string("op")
        switch sub {
        case "rotate": return try transform(input, op: "rotate")
        case "delete": return try selectPages(input, mode: "delete")
        case "extract": return try selectPages(input, mode: "extract")
        case "crop": return try resizeOp(input, op: "crop")
        default: return try reorder(input)
        }
    }

    // MARK: Render family

    static func renderImages(_ input: ToolInput, formatOverride: String?) throws -> ToolOutput {
        let slug = input.slug
        var format = formatOverride ?? input.options.string("format", default: "png")
        if slug == "pdf-to-images" && format.isEmpty { format = "png" }
        if format == "jpg" { format = "jpeg" }
        if format == "webp" || slug == "pdf-to-webp" {
            throw EngineError.unsupported(slug: slug, reason: "codec: WebP encoding is unavailable in the native app. Choose PNG or JPEG.")
        }
        if format == "images" {
            // Native fallback: render pages instead of extracting embedded XObjects.
            format = "png"
        }
        if format == "pdf-screenshot" {
            return try screenshot(input)
        }

        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let dpiOpt = input.options.double("dpi")
        let dpi = dpiOpt == 0 ? 150 : min(600, max(36, dpiOpt))
        let quality = input.options.double("quality", default: 0.9)
        var targets = Array(0..<src.pageCount)
        let pagesSpec = input.options.string("pages")
        if !pagesSpec.isEmpty {
            if pagesSpec.contains("-") || pagesSpec == "odd" || pagesSpec == "even" || pagesSpec == "all" {
                targets = try PdfPagesSupport.parsePageRanges(spec: pagesSpec, total: src.pageCount, slug: slug)
            } else {
                var parsed: [Int] = []
                for token in pagesSpec.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
                    if let n = Int(token), n >= 1, n <= src.pageCount { parsed.append(n - 1) }
                }
                targets = parsed
            }
        }
        guard !targets.isEmpty else {
            throw PdfPagesSupport.invalid(slug, "No pages selected.")
        }
        let ext = format == "jpeg" ? "jpg" : "png"
        let mime = format == "jpeg" ? "image/jpeg" : "image/png"
        let typeId = format == "jpeg" ? "public.jpeg" : "public.png"
        var files: [NamedBytes] = []
        for idx in targets {
            try PdfPagesSupport.checkCancelled()
            guard let page = src.page(at: idx) else { continue }
            let image = try PdfPagesSupport.renderPage(page, scale: dpi / 72)
            let data = try PdfPagesSupport.encodeImage(image, format: format, quality: quality, slug: slug)
            files.append(NamedBytes(name: PdfPagesSupport.safeName(file.name, "page-\(idx + 1)", ext: ext), data: data, typeIdentifier: typeId))
        }
        let preview = PreviewPayload(kind: .image, data: files.first?.data, mime: mime)
        return ToolOutput(
            preview: preview, files: files,
            metadata: ["pages": .number(Double(files.count)), "format": .string(format), "dpi": .number(dpi)]
        )
    }

    static func screenshot(_ input: ToolInput) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        let o = input.options
        let pageOpt = Int(o.double("page", default: 1))
        let pageIndex = min(src.pageCount - 1, max(0, pageOpt - 1))
        guard let page = src.page(at: pageIndex) else {
            throw PdfPagesSupport.invalid(slug, "No pages selected.")
        }
        let regionX = o.double("x")
        let regionY = o.double("y")
        let regionW = o.double("width", default: 400)
        let regionH = o.double("height", default: 300)
        let scaleOpt = o.double("scale", default: 2)
        let scale = min(4, max(0.25, scaleOpt == 0 ? 2 : scaleOpt))
        let box = page.bounds(for: .mediaBox)
        let outW = max(1, Int((regionW * scale).rounded()))
        let outH = max(1, Int((regionH * scale).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw EngineError.ioFailure(message: "Could not render the page.")
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.saveGState()
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        // Region x/y are measured from the top-left in the web tool.
        ctx.translateBy(x: -regionX - box.origin.x, y: -(Double(box.height) - regionY - regionH) - box.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()
        guard let image = ctx.makeImage() else {
            throw EngineError.ioFailure(message: "Could not render the page.")
        }
        let data = try PdfPagesSupport.encodeImage(image, format: "png", quality: 1, slug: slug)
        let name = PdfPagesSupport.safeName(file.name, "page-\(pageIndex + 1)-crop", ext: "png")
        let preview = PreviewPayload(kind: .image, data: data, mime: "image/png", width: outW, height: outH)
        return ToolOutput(
            preview: preview,
            files: [NamedBytes(name: name, data: data, typeIdentifier: "public.png")],
            metadata: [
                "page": .number(Double(pageIndex + 1)),
                "width": .number(regionW),
                "height": .number(regionH),
            ]
        )
    }

    // MARK: To HTML

    static func toHTML(_ input: ToolInput) throws -> ToolOutput {
        let slug = input.slug
        let file = try PdfPagesSupport.requireFile(input)
        let src = try PdfPagesSupport.load(file, slug: slug, options: input.options)
        var sections: [String] = []
        for i in 0..<src.pageCount {
            try PdfPagesSupport.checkCancelled()
            let text = src.page(at: i)?.string ?? ""
            let paragraphs = splitParagraphs(text)
            let inner = paragraphs.map { "  <p>\(PdfPagesSupport.escapeHTML($0))</p>" }.joined(separator: "\n")
            sections.append("<section class=\"pdf-page\" data-page=\"\(i + 1)\">\n\(inner)\n</section>")
        }
        let html = "<!doctype html>\n<html lang=\"en\">\n<head><meta charset=\"utf-8\"><title>\(PdfPagesSupport.escapeHTML(file.name))</title></head>\n<body>\n\(sections.joined(separator: "\n"))\n</body>\n</html>"
        let preview = PreviewPayload(kind: .html, html: html, data: Data(html.utf8), mime: "text/html")
        return ToolOutput(
            text: html,
            preview: preview,
            files: [NamedBytes(name: "document.html", data: Data(html.utf8), typeIdentifier: "public.html")],
            metadata: ["pages": .number(Double(src.pageCount))],
            notice: "Only the embedded text layer is converted. Images and tables become plain paragraphs."
        )
    }

    static func splitParagraphs(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var whitespaceRun = 0
        var seenNewline = false
        for ch in text {
            if ch == "\n" {
                if whitespaceRun >= 1 || seenNewline {
                    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { parts.append(trimmed) }
                    current = ""
                } else {
                    current.append(ch)
                }
                whitespaceRun = 0
                seenNewline = true
                continue
            }
            if ch == " " || ch == "\t" || ch == "\r" {
                whitespaceRun += 1
                if whitespaceRun >= 2 {
                    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { parts.append(trimmed) }
                    current = ""
                    whitespaceRun = 0
                } else {
                    current.append(ch)
                }
                continue
            }
            whitespaceRun = 0
            seenNewline = false
            current.append(ch)
        }
        let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { parts.append(trimmed) }
        return parts
    }
}
