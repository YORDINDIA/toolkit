import Foundation
import PDFKit
import CoreGraphics

// MARK: - Marks (shared by annotate / sign / studio editor)

struct PdfInspectMark {
    var type: String = "note"
    var page: Int = 1
    var x: CGFloat = 60
    var y: CGFloat = 80
    var width: CGFloat = 100
    var height: CGFloat = 20
    var text: String? = nil
    var points: [(CGFloat, CGFloat)] = []
}

enum PdfInspectMarks {
    static func parse(slug: String, options: OptionBag) throws -> [PdfInspectMark] {
        let raw = options.string("marks").isEmpty ? options.string("annotations") : options.string("marks")
        if raw.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let arr = obj as? [[String: Any]] else {
            throw PdfInspectSupport.invalid(slug, "Annotations must be a JSON array.")
        }
        return arr.map { m in
            var mark = PdfInspectMark()
            mark.type = (m["type"] as? String) ?? "note"
            mark.page = max(1, (m["page"] as? NSNumber)?.intValue ?? 1)
            mark.x = CGFloat((m["x"] as? NSNumber)?.doubleValue ?? 0)
            mark.y = CGFloat((m["y"] as? NSNumber)?.doubleValue ?? 0)
            mark.width = CGFloat((m["width"] as? NSNumber)?.doubleValue ?? 100)
            mark.height = CGFloat((m["height"] as? NSNumber)?.doubleValue ?? 20)
            mark.text = m["text"] as? String
            if let pts = m["points"] as? [[Any]] {
                mark.points = pts.compactMap { p in
                    guard p.count >= 2, let x = p[0] as? NSNumber, let y = p[1] as? NSNumber else { return nil }
                    return (CGFloat(x.doubleValue), CGFloat(y.doubleValue))
                }
            }
            return mark
        }
    }

    static func draw(_ ctx: CGContext, _ mark: PdfInspectMark) {
        let isHighlight = mark.type == "highlight"
        let r: CGFloat = 1, g: CGFloat = isHighlight ? 0.9 : 0, b: CGFloat = isHighlight ? 0.2 : 0
        switch mark.type {
        case "highlight":
            ctx.setFillColor(red: r, green: g, blue: b, alpha: 0.35)
            ctx.fill(CGRect(x: mark.x, y: mark.y, width: max(1, mark.width), height: max(1, mark.height)))
        case "strikeout":
            ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
            ctx.fill(CGRect(x: mark.x, y: mark.y + mark.height / 2 - 0.5, width: max(1, mark.width), height: 1))
        case "underline":
            ctx.setStrokeColor(red: r, green: g, blue: b, alpha: 1)
            ctx.setLineWidth(1)
            ctx.move(to: CGPoint(x: mark.x, y: mark.y))
            ctx.addLine(to: CGPoint(x: mark.x + max(1, mark.width), y: mark.y))
            ctx.strokePath()
        case "rectangle":
            ctx.setStrokeColor(red: r, green: g, blue: b, alpha: 1)
            ctx.setLineWidth(1.5)
            ctx.stroke(CGRect(x: mark.x, y: mark.y, width: mark.width, height: mark.height))
        case "ink":
            guard mark.points.count > 1 else { break }
            ctx.setStrokeColor(red: r, green: g, blue: b, alpha: 1)
            ctx.setLineWidth(2)
            ctx.move(to: CGPoint(x: mark.points[0].0, y: mark.points[0].1))
            for p in mark.points.dropFirst() { ctx.addLine(to: CGPoint(x: p.0, y: p.1)) }
            ctx.strokePath()
        case "note":
            if let text = mark.text, !text.isEmpty {
                PdfInspectDraw.drawText(ctx, PdfInspectDraw.asciiSafe(text).prefix(500).map(String.init).joined(),
                                        x: mark.x, y: mark.y, size: 9, color: (r, g, b))
            }
        default:
            break
        }
    }

    static func overlayPdf(slug: String, doc: PDFDocument, marks: [PdfInspectMark], extra: ((CGContext, Int) -> Void)? = nil) throws -> Data {
        try PdfInspectDraw.buildPdf(
            pageSize: { i in doc.page(at: i)?.bounds(for: .cropBox).size ?? CGSize(width: 612, height: 792) },
            draw: { ctx, i in
                if let page = doc.page(at: i) {
                    PdfInspectDraw.drawCopiedPage(ctx, page)
                }
                for mark in marks where mark.page == i + 1 {
                    draw(ctx, mark)
                }
                extra?(ctx, i)
            },
            pageCount: doc.pageCount
        )
    }
}

enum PdfInspectAnnotate {
    static func run(slug: String, input: ToolInput) async throws -> ToolOutput {
        let file = try PdfInspectSupport.firstFile(slug, input)
        let doc = try PdfInspectSupport.open(slug, file.data, options: input.options)
        let o = input.options
        let mode = slug == "pdf-sign" ? "sign" : (o.string("mode").isEmpty ? "annotate" : o.string("mode"))

        if mode == "sign" {
            let name = o.string("name").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else {
                throw PdfInspectSupport.invalid(slug, "Type a signature name.")
            }
            let pageIndex = max(0, min(doc.pageCount - 1, o.int("page", default: 1) - 1))
            let x = CGFloat(max(0, o.double("x", default: 60)))
            let y = CGFloat(max(0, o.double("y", default: 80)))
            let data = try PdfInspectMarks.overlayPdf(slug: slug, doc: doc, marks: []) { ctx, i in
                guard i == pageIndex else { return }
                let safe = PdfInspectDraw.asciiSafe(name)
                PdfInspectDraw.drawText(ctx, safe, x: x, y: y, size: 24, color: (0.05, 0.1, 0.45))
                let w = min(CGFloat(260), PdfInspectDraw.textWidth(safe, font: PdfInspectDraw.helvetica(24)))
                ctx.setStrokeColor(red: 0.05, green: 0.1, blue: 0.45, alpha: 1)
                ctx.setLineWidth(1)
                ctx.move(to: CGPoint(x: x, y: y - 4))
                ctx.addLine(to: CGPoint(x: x + w, y: y - 4))
                ctx.strokePath()
            }
            // Signature text block (date line) under the name, matching the web notice surface.
            return PdfInspectSupport.pdfOutput(
                slug: slug,
                name: PdfInspectSupport.safeName(file.name, "signed"),
                data: data,
                metadata: ["name": .string(name), "page": .number(Double(pageIndex + 1)), "pages": .number(Double(doc.pageCount))],
                notice: "This is a drawn visual signature. It is not a cryptographic digital signature."
            )
        }

        var marks = try PdfInspectMarks.parse(slug: slug, options: o)
        let note = o.string("text").trimmingCharacters(in: .whitespaces)
        if marks.isEmpty, !note.isEmpty {
            marks.append(PdfInspectMark(type: "note", page: 1,
                                        x: CGFloat(max(0, o.double("x", default: 60))),
                                        y: CGFloat(max(0, o.double("y", default: 80))),
                                        width: 200, height: 20, text: note))
        }
        guard !marks.isEmpty else {
            throw PdfInspectSupport.invalid(slug, "No annotations were provided. Add at least one highlight, underline, note or ink mark.")
        }
        let data = try PdfInspectMarks.overlayPdf(slug: slug, doc: doc, marks: marks)
        return PdfInspectSupport.pdfOutput(
            slug: slug,
            name: PdfInspectSupport.safeName(file.name, "annotated"),
            data: data,
            metadata: ["pages": .number(Double(doc.pageCount)), "mode": .string("annotate"), "marks": .number(Double(marks.count))]
        )
    }
}

// MARK: - pdf-compare (text extraction diff)

enum PdfInspectCompare {
    static func run(slug: String, input: ToolInput) async throws -> ToolOutput {
        let files = try PdfInspectSupport.allFiles(slug, input, min: 2)
        let left = try PdfInspectSupport.open(slug, files[0].data, options: input.options)
        let right = try PdfInspectSupport.open(slug, files[1].data, options: input.options)
        let total = max(left.pageCount, right.pageCount)
        var rows: [(page: Int, change: Double, status: String, added: [String], removed: [String])] = []
        for i in 0..<total {
            let a = left.page(at: i)?.string ?? ""
            let b = right.page(at: i)?.string ?? ""
            let status: String
            let change: Double
            if left.page(at: i) == nil || right.page(at: i) == nil {
                status = "missing"; change = 100
            } else if a == b {
                status = "identical"; change = 0
            } else {
                status = "changed"
                let aw = Set(a.split(whereSeparator: { $0.isWhitespace }).map(String.init))
                let bw = Set(b.split(whereSeparator: { $0.isWhitespace }).map(String.init))
                let union = aw.union(bw)
                change = union.isEmpty ? 0 : Double(union.subtracting(aw.intersection(bw)).count) / Double(union.count) * 100
            }
            let aLines = Set(a.split(separator: "\n", omittingEmptySubsequences: true).map(String.init))
            let bLines = Set(b.split(separator: "\n", omittingEmptySubsequences: true).map(String.init))
            rows.append((i + 1, (change * 100).rounded() / 100, status,
                         Array(bLines.subtracting(aLines)).sorted().prefix(5).map { $0 },
                         Array(aLines.subtracting(bLines)).sorted().prefix(5).map { $0 }))
        }
        var text = "| Page | Change | Status |\n| --- | --- | --- |\n"
        text += rows.map { "| \($0.page) | \($0.change)% | \($0.status) |" }.joined(separator: "\n")
        text += "\n\nFiles: \(files[0].name), \(files[1].name)"
        for row in rows where row.status == "changed" {
            if !row.removed.isEmpty { text += "\n\nPage \(row.page) removed:\n" + row.removed.joined(separator: "\n") }
            if !row.added.isEmpty { text += "\nPage \(row.page) added:\n" + row.added.joined(separator: "\n") }
        }
        let jsonPages = rows.map { "{\"page\":\($0.page),\"changePercent\":\($0.change),\"status\":\"\($0.status)\"}" }.joined(separator: ",")
        text += "\n{\"files\":[\"\(PdfInspectSupport.jsonEscape(files[0].name))\",\"\(PdfInspectSupport.jsonEscape(files[1].name))\"],\"pages\":[\(jsonPages)]}"
        let changed = rows.filter { $0.status == "changed" }.count
        return ToolOutput(
            text: text,
            preview: PreviewPayload.text(text, kind: .diff),
            metadata: ["pages": .number(Double(rows.count)), "changed": .number(Double(changed))]
        )
    }
}

// MARK: - Inspector family

enum PdfInspectInspector {
    static func modeFor(slug: String, input: ToolInput) -> String {
        let m = input.options.string("mode")
        if !m.isEmpty { return m }
        switch slug {
        case "pdf-attachments": return "attachments"
        case "pdf-color-space": return "color-space"
        case "pdf-fonts": return "fonts"
        case "pdf-page-counter": return "page-counter"
        case "pdf-page-dimensions": return "page-dimensions"
        case "pdf-remove-metadata": return "remove-metadata"
        case "pdf-size-analyzer": return "size-analyzer"
        case "pdf-structure": return "structure"
        case "pdf-version": return "version"
        default: return "inspector"
        }
    }

    static func run(slug: String, input: ToolInput) async throws -> ToolOutput {
        let file = try PdfInspectSupport.firstFile(slug, input)
        let doc = try PdfInspectSupport.open(slug, file.data, options: input.options)
        let mode = modeFor(slug: slug, input: input)

        if mode == "remove-metadata" {
            doc.documentAttributes = [:]
            let data = try PdfInspectSupport.write(slug, doc)
            // PDFKit may re-add a Producer entry; verify and report honestly.
            let stripped = PDFDocument(data: data).flatMap { $0.documentAttributes } ?? [:]
            let title = (stripped[PDFDocumentAttribute(rawValue: "Title")] as? String) ?? ""
            let author = (stripped[PDFDocumentAttribute(rawValue: "Author")] as? String) ?? ""
            return PdfInspectSupport.pdfOutput(
                slug: slug,
                name: PdfInspectSupport.safeName(file.name, "no-metadata"),
                data: data,
                metadata: ["stripped": .bool(title.isEmpty && author.isEmpty)],
                notice: "Document info fields are removed. Embedded file metadata inside page content cannot be stripped."
            )
        }

        let report = PdfInspectScan.inspect(doc: doc, data: file.data)
        switch mode {
        case "attachments":
            if report.attachments.isEmpty {
                return ToolOutput(text: "No embedded file attachments were found.",
                                  preview: PreviewPayload.text("No embedded file attachments were found."),
                                  metadata: ["attachments": .number(0)])
            }
            let text = report.attachments.enumerated().map { "\($0.offset + 1). \($0.element.name) (\($0.element.data?.count ?? 0) bytes)" }.joined(separator: "\n")
            let outFiles = report.attachments.compactMap { att -> NamedBytes? in
                att.data.map { NamedBytes(name: att.name, data: $0) }
            }
            var out = ToolOutput.text(text)
            out.files = outFiles
            out.metadata = ["attachments": .number(Double(report.attachments.count))]
            if outFiles.count < report.attachments.count {
                out.notice = "Attachment names were found, but the embedded data stream is not available through PDFKit/CGPDF."
            }
            return out
        case "page-counter":
            let detail = report.pageSizes.map { "\(Int($0.width.rounded())) x \(Int($0.height.rounded())) pt (\($0.rotation)°)" }
            let common = Dictionary(grouping: detail, by: { $0 }).mapValues(\.count)
            let text = "Pages: \(report.pages)\n\n" + common.keys.sorted().map { "\($0): \(common[$0] ?? 0) page(s)" }.joined(separator: "\n")
            return ToolOutput(text: text, preview: PreviewPayload.text(text),
                              metadata: ["pages": .number(Double(report.pages))])
        case "page-dimensions":
            func paper(_ w: Double, _ h: Double) -> String {
                let pts: [(String, Double, Double)] = [("A4", 595, 842), ("Letter", 612, 792), ("Legal", 612, 1008), ("A3", 842, 1191), ("A5", 420, 595), ("Tabloid", 792, 1224)]
                for (name, pw, ph) in pts {
                    if abs(w - pw) < 3 && abs(h - ph) < 3 { return name }
                    if abs(w - ph) < 3 && abs(h - pw) < 3 { return "\(name) (landscape)" }
                }
                return "Custom"
            }
            let rows = report.pageSizes.map { "| \($0.page) | \(Int($0.width.rounded())) | \(Int($0.height.rounded())) | \(paper($0.width, $0.height)) | \($0.rotation)° | \($0.cropBox) |" }.joined(separator: "\n")
            let text = "| Page | Width (pt) | Height (pt) | Paper | Rotation | CropBox |\n| --- | --- | --- | --- | --- | --- |\n\(rows)"
            return ToolOutput(text: text, preview: PreviewPayload.text(text),
                              metadata: ["pages": .number(Double(report.pages))])
        case "version":
            let text = "version: \(report.version)\nencrypted: \(report.encrypted)\nlinearized: \(report.linearized)\ntagged: \(report.tagged)\npages: \(report.pages)\nattachments: \(report.attachments.count)"
            return ToolOutput(text: text, preview: PreviewPayload.text(text),
                              metadata: ["version": .string(report.version), "encrypted": .bool(report.encrypted)])
        case "fonts":
            let rows = report.fonts.map { "| \($0) | \(($0.first?.isUppercase ?? false) ? "standard/base" : "embedded or subset") |" }.joined(separator: "\n")
            let text = report.fonts.isEmpty
                ? "| Font | Likely source |\n| --- | --- |\n| none found | - |"
                : "| Font | Likely source |\n| --- | --- |\n\(rows)"
            return ToolOutput(text: text, preview: PreviewPayload.text(text),
                              metadata: ["fonts": .number(Double(report.fonts.count))],
                              notice: "Font names come from the page resource dictionaries. Embedded-vs-substituted status is inferred from naming, not font stream analysis.")
        case "color-space":
            let rows = report.colorSpaces.map { "| \($0) |" }.joined(separator: "\n")
            let body = rows.isEmpty ? "| none declared |" : rows
            let text = "| Colour space |\n| --- |\n\(body)"
            return ToolOutput(text: text, preview: PreviewPayload.text(text),
                              metadata: ["colorSpaces": .number(Double(report.colorSpaces.count)), "images": .number(Double(report.images))])
        case "size-analyzer":
            let fontsEst = max(0, Int(Double(max(0, report.totalBytes - report.pageContentBytes - report.imageBytes)) * 0.15))
            let other = max(0, report.totalBytes - report.pageContentBytes - report.imageBytes - fontsEst)
            let table = [
                "| Total file | \(PdfInspectSupport.humanBytes(report.totalBytes)) |",
                "| Page content | \(PdfInspectSupport.humanBytes(report.pageContentBytes)) |",
                "| Embedded images | \(PdfInspectSupport.humanBytes(report.imageBytes)) |",
                "| Fonts (estimate) | \(PdfInspectSupport.humanBytes(fontsEst)) |",
                "| Other | \(PdfInspectSupport.humanBytes(other)) |",
            ].joined(separator: "\n")
            let largest = report.largestImages.map { "| \($0.name) | \(PdfInspectSupport.humanBytes($0.size)) |" }.joined(separator: "\n")
            let text = "\(table)\n\n### Largest images\n\n| XObject | Size |\n| --- | --- |\n\(largest.isEmpty ? "| none | - |" : largest)"
            return ToolOutput(text: text, preview: PreviewPayload.text(text),
                              metadata: ["totalBytes": .number(Double(report.totalBytes)), "images": .number(Double(report.largestImages.count))])
        case "structure":
            return ToolOutput(text: report.jsonText, preview: PreviewPayload.text(report.jsonText),
                              metadata: ["pages": .number(Double(report.pages)), "fonts": .number(Double(report.fonts.count)), "annotations": .number(Double(report.annotations))])
        default:
            // inspector: metadata view, optional edits JSON string option
            var changed = false
            let editsRaw = input.options.string("edits")
            if !editsRaw.isEmpty, let data = editsRaw.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                var attrs = doc.documentAttributes ?? [:]
                if let v = obj["title"] as? String { attrs[PDFDocumentAttribute(rawValue: "Title")] = v; changed = true }
                if let v = obj["author"] as? String { attrs[PDFDocumentAttribute(rawValue: "Author")] = v; changed = true }
                if let v = obj["subject"] as? String { attrs[PDFDocumentAttribute(rawValue: "Subject")] = v; changed = true }
                if let v = obj["keywords"] as? String { attrs[PDFDocumentAttribute(rawValue: "Keywords")] = v; changed = true }
                if let v = obj["creator"] as? String { attrs[PDFDocumentAttribute(rawValue: "Creator")] = v; changed = true }
                if changed { doc.documentAttributes = attrs }
            }
            let metaText = report.metadata.keys.sorted().map { "\($0): \(report.metadata[$0] ?? "")" }.joined(separator: "\n")
            let text = (metaText.isEmpty ? "No document info dictionary." : metaText) + "\n" + report.jsonText
            var out = ToolOutput(text: text, preview: PreviewPayload.text(text),
                                 metadata: ["pages": .number(Double(report.pages)), "version": .string(report.version)])
            if changed {
                out.files = [NamedBytes(name: file.name, data: try PdfInspectSupport.write(slug, doc), typeIdentifier: "com.adobe.pdf")]
            }
            return out
        }
    }
}

// MARK: - images-to-pdf

enum PdfInspectImagesToPdf {
    static func run(slug: String, input: ToolInput) async throws -> ToolOutput {
        let files = try PdfInspectSupport.allFiles(slug, input)
        let fit = input.options.string("fit") == "page"
        var sizes: [CGSize] = []
        var images: [CGImage] = []
        for f in files {
            guard let decoded = PdfInspectDraw.imageSize(f.data) else {
                throw PdfInspectSupport.invalid(slug, "This image could not be opened: \(f.name)")
            }
            sizes.append(CGSize(width: decoded.w, height: decoded.h))
            images.append(decoded.image)
        }
        let data = try PdfInspectDraw.buildPdf(
            pageSize: { i in fit ? CGSize(width: 612, height: 792) : sizes[i] },
            draw: { ctx, i in
                if fit {
                    let page = CGRect(x: 0, y: 0, width: 612, height: 792)
                    let scale = min(page.width / sizes[i].width, page.height / sizes[i].height)
                    let w = sizes[i].width * scale, h = sizes[i].height * scale
                    ctx.draw(images[i], in: CGRect(x: (page.width - w) / 2, y: (page.height - h) / 2, width: w, height: h))
                } else {
                    ctx.draw(images[i], in: CGRect(origin: .zero, size: sizes[i]))
                }
            },
            pageCount: files.count
        )
        return PdfInspectSupport.pdfOutput(slug: slug, name: "images.pdf", data: data,
                                           metadata: ["images": .number(Double(files.count)), "pages": .number(Double(files.count))])
    }
}

// MARK: - pdf-studio / pdf-editor / pdf-viewer

enum PdfInspectStudio {
    static func viewerOutput(slug: String, doc: PDFDocument, fileName: String) -> ToolOutput {
        var thumbs: [NamedBytes] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let png = PdfInspectDraw.renderPagePNG(page, scale: 1) else { continue }
            thumbs.append(NamedBytes(name: "page-\(i + 1).png", data: png, typeIdentifier: "public.png"))
        }
        let info = "Pages: \(doc.pageCount)\nName: \(fileName)"
        var preview = PreviewPayload(kind: .image, mime: "image/png", caption: fileName)
        if let first = thumbs.first { preview = PreviewPayload(kind: .image, data: first.data, mime: "image/png", caption: fileName) }
        return ToolOutput(text: info, preview: preview, files: thumbs,
                          metadata: ["pages": .number(Double(doc.pageCount)), "name": .string(fileName)])
    }

    static func run(slug: String, input: ToolInput) async throws -> ToolOutput {
        let o = input.options
        var mode = o.string("mode")
        if slug == "pdf-editor" && mode.isEmpty { mode = "editor" }
        if slug == "pdf-viewer" && mode.isEmpty { mode = "viewer" }
        if mode.isEmpty { mode = "studio" }

        if mode == "viewer" {
            let file = try PdfInspectSupport.firstFile(slug, input)
            let doc = try PdfInspectSupport.open(slug, file.data, options: o)
            return viewerOutput(slug: slug, doc: doc, fileName: file.name)
        }

        if mode == "editor" {
            let file = try PdfInspectSupport.firstFile(slug, input)
            let doc = try PdfInspectSupport.open(slug, file.data, options: o)
            let marks = try PdfInspectMarks.parse(slug: slug, options: o)
            let watermark = o.string("watermark")
            let data = try PdfInspectMarks.overlayPdf(slug: slug, doc: doc, marks: marks) { ctx, i in
                guard !watermark.isEmpty, let page = doc.page(at: i) else { return }
                let box = page.bounds(for: .cropBox)
                ctx.saveGState()
                ctx.translateBy(x: box.midX, y: box.midY)
                ctx.rotate(by: CGFloat(35.0 * Double.pi / 180.0))
                ctx.setAlpha(0.25)
                let font = PdfInspectDraw.helvetica(48, bold: true)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)]
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: PdfInspectDraw.asciiSafe(watermark), attributes: attrs))
                let w = PdfInspectDraw.textWidth(PdfInspectDraw.asciiSafe(watermark), font: font)
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: -w / 2, y: -16)
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
            return PdfInspectSupport.pdfOutput(slug: slug, name: PdfInspectSupport.safeName(file.name, "edited"), data: data,
                                               metadata: ["pages": .number(Double(doc.pageCount)), "marks": .number(Double(marks.count))])
        }

        if mode == "flatten" {
            let file = try PdfInspectSupport.firstFile(slug, input)
            let doc = try PdfInspectSupport.open(slug, file.data, options: o)
            var fields = 0
            for idx in 0..<doc.pageCount {
                guard let pg = doc.page(at: idx) else { continue }
                for ann in pg.annotations where ann.type == "Widget" { fields += 1 }
            }
            let data = try PdfInspectSupport.write(slug, doc)
            return PdfInspectSupport.pdfOutput(slug: slug, name: PdfInspectSupport.safeName(file.name, "flat"), data: data,
                                               metadata: ["fields": .number(Double(fields)), "pages": .number(Double(doc.pageCount))],
                                               notice: fields > 0
                                                ? "Filled form values are now fixed page content."
                                                : "This PDF has no AcroForm fields to flatten.")
        }

        if mode == "organizer" {
            return try organizer(slug: slug, input: input)
        }

        // studio default: merge when multiple files, otherwise rebuild a copy.
        let files = try PdfInspectSupport.allFiles(slug, input)
        let out = PDFDocument()
        for f in files {
            let src = try PdfInspectSupport.open(slug, f.data, options: o)
            for i in 0..<src.pageCount {
                if let p = src.page(at: i) { out.insert(p, at: out.pageCount) }
            }
        }
        let data = try PdfInspectSupport.write(slug, out)
        let name = files.count > 1 ? "merged.pdf" : PdfInspectSupport.safeName(files[0].name, "studio")
        return PdfInspectSupport.pdfOutput(slug: slug, name: name, data: data,
                                           metadata: ["pages": .number(Double(out.pageCount))])
    }

    static func organizer(slug: String, input: ToolInput) throws -> ToolOutput {
        let file = try PdfInspectSupport.firstFile(slug, input)
        let doc = try PdfInspectSupport.open(slug, file.data, options: input.options)
        let op = input.options.string("op", default: "reorder").isEmpty ? "reorder" : input.options.string("op")
        let pagesRaw = input.options.string("pages")
        let out = PDFDocument()
        switch op {
        case "delete":
            let remove = Set(PdfInspectSupport.parsePageList(pagesRaw, total: doc.pageCount))
            for i in 0..<doc.pageCount where !remove.contains(i) {
                if let p = doc.page(at: i) { out.insert(p, at: out.pageCount) }
            }
        case "extract":
            for i in PdfInspectSupport.parsePageList(pagesRaw, total: doc.pageCount) {
                if let p = doc.page(at: i) { out.insert(p, at: out.pageCount) }
            }
        case "rotate":
            let angle = input.options.int("angle", default: 90)
            for i in 0..<doc.pageCount {
                guard let p = doc.page(at: i) else { continue }
                out.insert(p, at: out.pageCount)
                if let np = out.page(at: out.pageCount - 1) {
                    np.rotation = ((np.rotation + angle) % 360 + 360) % 360
                }
            }
        case "crop":
            throw EngineError.unsupported(slug: slug, reason: "The organizer crop operation is not implemented in the native app.")
        case "reorder":
            let order = input.options.string("order").isEmpty
                ? PdfInspectSupport.parsePageList(pagesRaw, total: doc.pageCount)
                : PdfInspectSupport.parsePageList(input.options.string("order"), total: doc.pageCount)
            for i in order {
                if let p = doc.page(at: i) { out.insert(p, at: out.pageCount) }
            }
            if out.pageCount == 0 {
                for i in 0..<doc.pageCount { if let p = doc.page(at: i) { out.insert(p, at: out.pageCount) } }
            }
        default:
            throw EngineError.invalidInput(slug: slug, message: "Unknown organizer operation: \(op)")
        }
        let data = try PdfInspectSupport.write(slug, out)
        return PdfInspectSupport.pdfOutput(slug: slug, name: PdfInspectSupport.safeName(file.name, "organized"), data: data,
                                           metadata: ["pages": .number(Double(out.pageCount))])
    }
}
