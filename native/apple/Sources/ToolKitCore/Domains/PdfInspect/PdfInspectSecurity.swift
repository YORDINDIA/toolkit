import Foundation
import PDFKit
import CoreGraphics

// MARK: - pdf-protect / pdf-change-password / pdf-restrict / pdf-unlock

enum PdfInspectSecurity {
    static func checkPassword(_ slug: String, _ value: String, label: String) throws -> String {
        if value.isEmpty {
            throw PdfInspectSupport.invalid(slug, "Enter a \(label).")
        }
        if value.utf8.count > 127 {
            throw PdfInspectSupport.invalid(slug, "The \(label) is longer than 127 bytes. Use a shorter one.")
        }
        return value
    }

    static func permissions(allowPrinting: Bool, allowCopying: Bool, allowEditing: Bool) -> UInt {
        var bits: UInt = PDFAccessPermissions.allowsContentAccessibility.rawValue
        if allowPrinting { bits |= PDFAccessPermissions.allowsLowQualityPrinting.rawValue | PDFAccessPermissions.allowsHighQualityPrinting.rawValue }
        if allowCopying { bits |= PDFAccessPermissions.allowsContentCopying.rawValue | PDFAccessPermissions.allowsContentAccessibility.rawValue }
        if allowEditing { bits |= PDFAccessPermissions.allowsDocumentChanges.rawValue | PDFAccessPermissions.allowsDocumentAssembly.rawValue | PDFAccessPermissions.allowsCommenting.rawValue | PDFAccessPermissions.allowsFormFieldEntry.rawValue }
        return bits
    }

    static func encrypt(slug: String, input: ToolInput, mode: String) async throws -> ToolOutput {
        let file = try PdfInspectSupport.firstFile(slug, input)
        let o = input.options
        let doc = try PdfInspectSupport.open(slug, file.data, options: o)

        let userPassword: String
        let ownerPassword: String
        let allowedByDefault = mode != "restrict"
        let allowPrinting = o.bool("allowPrinting", default: allowedByDefault)
        let allowCopying = o.bool("allowCopying", default: allowedByDefault)
        let allowEditing = o.bool("allowEditing", default: allowedByDefault)

        if mode == "restrict" {
            ownerPassword = try checkPassword(slug, o.string("ownerPassword"), label: "owner password")
            userPassword = ""
        } else {
            let label = mode == "protect" ? "password" : "new password"
            userPassword = try checkPassword(slug, o.string("password"), label: label)
            let ownerRaw = o.string("ownerPassword")
            ownerPassword = ownerRaw.isEmpty
                ? userPassword
                : try checkPassword(slug, ownerRaw, label: "owner password")
        }

        let perms = permissions(allowPrinting: allowPrinting, allowCopying: allowCopying, allowEditing: allowEditing)
        var writeOptions: [PDFDocumentWriteOption: Any] = [
            .ownerPasswordOption: ownerPassword,
            .accessPermissionsOption: NSNumber(value: Int(perms)),
        ]
        if !userPassword.isEmpty {
            writeOptions[.userPasswordOption] = userPassword
        }
        let plainDoc = PdfInspectSupport.rebuilt(doc)
        let data = try PdfInspectSupport.write(slug, plainDoc, options: writeOptions)

        let (suffix, notice): (String, String)
        switch mode {
        case "restrict":
            (suffix, notice) = ("restricted", "Restrictions use AES-256. Anyone can open the file without a password. Most readers enforce the restrictions, but a determined user can bypass them. The owner password is needed to change them later.")
        case "change-password":
            (suffix, notice) = ("password-changed", "The password is replaced with AES-256. The old password no longer opens the file.")
        default:
            (suffix, notice) = ("protected", "The PDF is encrypted with AES-256. Anyone who opens it needs the password. If the password is lost, the file cannot be recovered.")
        }
        return PdfInspectSupport.pdfOutput(
            slug: slug,
            name: PdfInspectSupport.safeName(file.name, suffix),
            data: data,
            metadata: [
                "encrypted": .bool(true),
                "algorithm": .string("AES-256"),
                "openPassword": .bool(!userPassword.isEmpty),
                "printing": .bool(allowPrinting),
                "copying": .bool(allowCopying),
                "editing": .bool(allowEditing),
                "permissions": .number(Double(Int(perms))),
            ],
            notice: notice
        )
    }

    static func unlock(slug: String, input: ToolInput) async throws -> ToolOutput {
        let file = try PdfInspectSupport.firstFile(slug, input)
        let wasEncryptedHint = String(decoding: file.data.prefix(8192), as: UTF8.self).contains("/Encrypt")
        let doc = try PdfInspectSupport.open(slug, file.data, options: input.options)
        let wasEncrypted = doc.isEncrypted || wasEncryptedHint
        let data = try PdfInspectSupport.write(slug, PdfInspectSupport.rebuilt(doc))
        return PdfInspectSupport.pdfOutput(
            slug: slug,
            name: PdfInspectSupport.safeName(file.name, "unlocked"),
            data: data,
            metadata: ["pages": .number(Double(doc.pageCount)), "wasEncrypted": .bool(wasEncrypted)],
            notice: "Encryption and restrictions are removed. The document content is preserved."
        )
    }
}

// MARK: - pdf-redact (true redaction: rasterize, black out, rebuild text-free)

struct PdfInspectRedactRegion: Decodable {
    var page: Int = 1
    var x: Double = 0
    var y: Double = 0
    var width: Double = 10
    var height: Double = 10
    var text: String? = nil

    enum CodingKeys: String, CodingKey { case page, x, y, width, height, text }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        page = max(1, (try? c.decode(Int.self, forKey: .page)) ?? Int((try? c.decode(Double.self, forKey: .page)) ?? 1))
        x = (try? c.decode(Double.self, forKey: .x)) ?? 0
        y = (try? c.decode(Double.self, forKey: .y)) ?? 0
        width = max(1, (try? c.decode(Double.self, forKey: .width)) ?? 10)
        height = max(1, (try? c.decode(Double.self, forKey: .height)) ?? 10)
        text = try? c.decode(String.self, forKey: .text)
    }
}

enum PdfInspectRedact {
    static func parseRegions(slug: String, input: ToolInput) throws -> [PdfInspectRedactRegion] {
        let raw = input.options.string("regions").isEmpty
            ? input.options.string("redactions")
            : input.options.string("regions")
        if raw.trimmingCharacters(in: .whitespaces).isEmpty { return [] }
        guard let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([PdfInspectRedactRegion].self, from: data) else {
            throw PdfInspectSupport.invalid(slug, "Redaction regions must be a JSON array of {page,x,y,width,height}.")
        }
        return decoded
    }

    static func findRegions(doc: PDFDocument, terms: [String]) -> [PdfInspectRedactRegion] {
        var regions: [PdfInspectRedactRegion] = []
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index), let text = page.string else { continue }
            let lower = text.lowercased()
            for term in terms {
                let needle = term.trimmingCharacters(in: .whitespaces).lowercased()
                guard !needle.isEmpty else { continue }
                var from = lower.startIndex
                while let found = lower.range(of: needle, range: from..<lower.endIndex) {
                    let ns = NSRange(found, in: text)
                    if let selection = page.selection(for: ns) {
                        let bounds = selection.bounds(for: page)
                        regions.append(PdfInspectRedactRegion(
                            page: index + 1, x: bounds.origin.x - 1, y: bounds.origin.y - 1,
                            width: bounds.width + 2, height: bounds.height + 2, text: term
                        ))
                    }
                    from = found.upperBound
                }
            }
        }
        return regions
    }

    static func run(slug: String, input: ToolInput) async throws -> ToolOutput {
        let file = try PdfInspectSupport.firstFile(slug, input)
        let doc = try PdfInspectSupport.open(slug, file.data, options: input.options)
        var regions = try parseRegions(slug: slug, input: input)
        let mode = input.options.string("mode", default: "draw")
        let findRaw = input.options.string("find")
        if mode == "search" || !findRaw.isEmpty {
            let terms = findRaw.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !terms.isEmpty else {
                throw PdfInspectSupport.invalid(slug, "Enter at least one term to find and redact.")
            }
            regions += findRegions(doc: doc, terms: terms)
        }
        guard !regions.isEmpty else {
            throw PdfInspectSupport.invalid(slug, "No redaction regions were provided.")
        }
        let dpi = input.options.double("dpi", default: 150)
        let scale = CGFloat(max(36, dpi) / 72)
        let pageCount = doc.pageCount

        final class Counter { var value = 0 }
        let counter = Counter()
        let data = try PdfInspectDraw.buildPdf(
            pageSize: { i in
                guard let p = doc.page(at: i) else { return CGSize(width: 612, height: 792) }
                return p.bounds(for: .cropBox).size
            },
            draw: { ctx, i in
                guard let page = doc.page(at: i) else { return }
                let box = page.bounds(for: .cropBox)
                // Render the page to a bitmap, paint redactions, then draw the image.
                let w = max(1, Int(box.width * scale)), h = max(1, Int(box.height * scale))
                guard let bctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                           space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                bctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                bctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
                bctx.scaleBy(x: scale, y: scale)
                bctx.translateBy(x: -box.origin.x, y: -box.origin.y)
                if let ref = doc.documentRef, let cg = ref.page(at: i + 1) {
                    bctx.drawPDFPage(cg)
                }
                bctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
                for region in regions where region.page == i + 1 && region.page >= 1 {
                    // Regions use PDF points from the bottom-left, like the web canvas conversion.
                    let rect = CGRect(x: region.x, y: region.y, width: region.width, height: region.height)
                    bctx.fill(rect)
                    counter.value += 1
                }
                if let image = bctx.makeImage() {
                    // bctx coordinates are scaled; reset CTM for image placement in page points.
                    ctx.draw(image, in: box)
                }
            },
            pageCount: pageCount
        )
        return PdfInspectSupport.pdfOutput(
            slug: slug,
            name: PdfInspectSupport.safeName(file.name, "redacted"),
            data: data,
            metadata: ["regions": .number(Double(counter.value)), "pages": .number(Double(pageCount))],
            notice: "Redacted pages are rasterized. The original text layer is discarded so removed content cannot be recovered from the output."
        )
    }
}

extension PdfInspectRedactRegion {
    init(page: Int, x: Double, y: Double, width: Double, height: Double, text: String? = nil) {
        self.page = page; self.x = x; self.y = y; self.width = width; self.height = height; self.text = text
    }
}
