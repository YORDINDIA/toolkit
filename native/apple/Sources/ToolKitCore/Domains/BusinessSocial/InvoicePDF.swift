import CoreGraphics
import CoreText
import Foundation

// MARK: - Business document options (mirrors src/features/business/helpers/pdf.ts)

struct BSLineItem {
    var description: String
    var quantity: Double
    var rate: Double
    var taxPercent: Double
}

struct BSInvoiceDoc {
    var title: String
    var reference: String
    var issueDate: String
    var dueDate: String?
    var from: [String]
    var to: [String]
    var items: [BSLineItem]
    var notes: String
    var currency: String
    var taxRate: Double
    var discountPercent: Double
    var showPrices: Bool
    var footer: String

    var subtotal: Double { items.reduce(0) { $0 + $1.quantity * $1.rate } }
    var discount: Double { subtotal * discountPercent / 100 }
    var itemTax: Double { items.reduce(0) { $0 + $1.quantity * $1.rate * $1.taxPercent / 100 } }
    var tax: Double { (subtotal - discount) * taxRate / 100 + itemTax }
    var total: Double { subtotal - discount + tax }
}

/// JS `value.toFixed(2)`; also normalises "-0.00" to "0.00" as JS does.
func bsMoney(_ value: Double, _ currency: String) -> String {
    var v = value
    if v == 0 { v = abs(v) }
    return "\(currency) \(String(format: "%.2f", v))"
}

private func bsListOption(_ o: OptionBag, _ key: String) -> [String] {
    guard let value = o.values[key] else { return [] }
    switch value {
    case .list(let items): return items
    case .string(let s):
        if s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        return s.components(separatedBy: CharacterSet(charactersIn: "\n,;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    default: return []
    }
}

private func bsParseItemLine(_ line: String) -> BSLineItem {
    let parts = line.split(separator: "|", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespaces) }
    func num(_ idx: Int) -> Double {
        guard parts.indices.contains(idx), let v = Double(parts[idx]) else { return 0 }
        return v
    }
    var qty = num(1)
    if qty == 0 { qty = 1 } // JS `Number(...) || 1`
    return BSLineItem(
        description: (parts.first?.isEmpty == false) ? parts[0] : "Item",
        quantity: qty,
        rate: num(2),
        taxPercent: num(3)
    )
}

private func bsParseLineItems(_ o: OptionBag) -> [BSLineItem] {
    if case .list(let raw) = o.values["items"] {
        return raw.map(bsParseItemLine)
    }
    let text = bsStr(o, "items", "")
    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map(bsParseItemLine)
    }
    return [BSLineItem(description: "Professional services", quantity: 1, rate: bsNum(o, "amount", 0), taxPercent: 0)]
}

func bsTodayISO() -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: Date())
}

func bsDocOptions(_ o: OptionBag, title: String, showPrices: Bool, slug: String) -> BSInvoiceDoc {
    var items: [BSLineItem]
    if slug == "invoice-hours" {
        let hoursRaw = bsNum(o, "hours", 10)
        // Web passes the item through parseLineItems object mapping: `quantity || 1`.
        let qty = hoursRaw == 0 ? 1 : hoursRaw
        items = [BSLineItem(
            description: bsStr(o, "description", "Professional services"),
            quantity: qty,
            rate: bsNum(o, "rate", 75),
            taxPercent: bsNum(o, "taxRate", 0)
        )]
    } else {
        items = bsParseLineItems(o)
    }
    let fromList = bsListOption(o, "from")
    let toList = bsListOption(o, "to")
    let due = bsStr(o, "dueDate", "")
    return BSInvoiceDoc(
        title: title,
        reference: bsStr(o, "number", bsStr(o, "reference", "DOC-001")),
        issueDate: bsStr(o, "date", bsTodayISO()),
        dueDate: due.isEmpty ? nil : due,
        from: fromList.isEmpty ? bsStr(o, "from", "Your company\n123 Business Street\nCity, State").components(separatedBy: "\n") : fromList,
        to: toList.isEmpty ? bsStr(o, "to", "Customer\nAddress").components(separatedBy: "\n") : toList,
        items: items,
        notes: bsStr(o, "notes", ""),
        currency: bsStr(o, "currency", "USD"),
        taxRate: bsNum(o, "taxRate", 0),
        discountPercent: bsNum(o, "discount", 0),
        showPrices: showPrices,
        footer: bsStr(o, "footer", "Generated locally. No data was sent to a server.")
    )
}

// MARK: - CoreGraphics PDF writer (no UIKit/AppKit types)

private final class BSPDFWriter {
    let ctx: CGContext
    let width: CGFloat = 595.28
    let height: CGFloat = 841.89
    let margin: CGFloat = 48
    var y: CGFloat = 0
    private var pageOpen = false

    let ink = CGColor(red: 0.12, green: 0.16, blue: 0.20, alpha: 1)
    let muted = CGColor(red: 0.42, green: 0.47, blue: 0.50, alpha: 1)
    let lineColor = CGColor(red: 0.85, green: 0.87, blue: 0.89, alpha: 1)
    let accent = CGColor(red: 0.12, green: 0.35, blue: 0.42, alpha: 1)
    let headerBg = CGColor(red: 0.94, green: 0.95, blue: 0.96, alpha: 1)

    init?(mutableData: CFMutableData) {
        guard let consumer = CGDataConsumer(data: mutableData) else { return nil }
        var box = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        self.ctx = ctx
    }

    func sanitized(_ s: String) -> String {
        var out = ""
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 32...126, 160...255: out.append(Character(scalar))
            case 8364: out.append("€") // WinAnsi euro in standard Helvetica fonts
            case 9: out.append(" ")
            default: out.append("?")
            }
        }
        return out
    }

    func font(_ size: CGFloat, bold: Bool = false) -> CTFont {
        let name = bold ? "Helvetica-Bold" : "Helvetica"
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    // kCTFontAttributeName ("CTFont") from CoreText; NSAttributedString.Key.font is AppKit/UIKit-only.
    static let ctFontKey = NSAttributedString.Key(rawValue: "CTFont")

    func widthOf(_ s: String, size: CGFloat, bold: Bool = false) -> CGFloat {
        let attr = NSAttributedString(string: s, attributes: [Self.ctFontKey: font(size, bold: bold)])
        let line = CTLineCreateWithAttributedString(attr)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    func wrap(_ text: String, size: CGFloat, maxWidth: CGFloat, bold: Bool = false) -> [String] {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if words.isEmpty { return [""] }
        var lines: [String] = []
        var current = ""
        for word in words {
            let candidate = current.isEmpty ? word : "\(current) \(word)"
            if widthOf(candidate, size: size, bold: bold) <= maxWidth || current.isEmpty {
                current = candidate
            } else {
                lines.append(current); current = word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    /// Long tokens never crash: hard-split anything wider than maxWidth.
    func wrapHard(_ text: String, size: CGFloat, maxWidth: CGFloat) -> [String] {
        var out: [String] = []
        for segment in wrap(text, size: size, maxWidth: maxWidth) {
            var rest = segment
            while widthOf(rest, size: size) > maxWidth && rest.count > 1 {
                var cut = rest.count / 2
                while cut > 1 && widthOf(String(rest.prefix(cut)), size: size) > maxWidth { cut -= 1 }
                out.append(String(rest.prefix(cut)))
                rest = String(rest.dropFirst(cut))
            }
            out.append(rest)
        }
        return out
    }

    func newPage(topBar: Bool = false) {
        if pageOpen { ctx.endPDFPage() }
        ctx.beginPDFPage(nil)
        pageOpen = true
        y = height - margin
        if topBar {
            ctx.setFillColor(accent)
            ctx.fill(CGRect(x: 0, y: height - 8, width: width, height: 8))
        }
    }

    func endPage() {
        if pageOpen { ctx.endPDFPage(); pageOpen = false }
    }

    func drawText(_ value: String, x: CGFloat, size: CGFloat = 10, bold: Bool = false, color: CGColor? = nil) {
        let clean = sanitized(value)
        let attr = NSAttributedString(string: clean, attributes: [Self.ctFontKey: font(size, bold: bold)])
        let line = CTLineCreateWithAttributedString(attr)
        ctx.setFillColor(color ?? ink)
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
    }

    /// Draw one baseline line, then advance y like the web `text()` helper.
    func text(_ value: String, x: CGFloat, size: CGFloat = 10, bold: Bool = false, color: CGColor? = nil, gap: CGFloat = 5) {
        if y < margin + 40 { newPage() }
        drawText(value, x: x, size: size, bold: bold, color: color)
        y -= size + gap
    }

    func hLine(at yy: CGFloat) {
        ctx.setStrokeColor(lineColor)
        ctx.setLineWidth(0.7)
        ctx.move(to: CGPoint(x: margin, y: yy))
        ctx.addLine(to: CGPoint(x: width - margin, y: yy))
        ctx.strokePath()
    }

    func drawFooter(_ doc: BSInvoiceDoc) {
        hLine(at: margin + 30)
        let saved = y
        y = margin + 14
        drawText(doc.footer, x: margin, size: 8, color: muted)
        if doc.showPrices {
            drawText("Total: \(bsMoney(doc.total, doc.currency))", x: width - margin - 120, size: 8, color: muted)
        }
        y = saved
    }
}

func bsBuildPDF(_ doc: BSInvoiceDoc, slug: String) throws -> Data {
    guard let mutableData = CFDataCreateMutable(nil, 0) else {
        throw EngineError.ioFailure(message: "Could not create PDF buffer.")
    }
    guard let w = BSPDFWriter(mutableData: mutableData) else {
        throw EngineError.ioFailure(message: "Could not create PDF context.")
    }
    let margin = w.margin
    let width = w.width

    w.newPage(topBar: true)
    w.text(doc.title.uppercased(), x: margin, size: 22, bold: true, color: w.accent, gap: 10)
    w.text("Reference: \(doc.reference)", x: margin, size: 10, color: w.muted)
    w.text("Issued: \(doc.issueDate)\(doc.dueDate.map { "   Due: \($0)" } ?? "")", x: margin, size: 10, color: w.muted, gap: 18)

    let leftX = margin
    let rightX: CGFloat = 320
    let blockTop = w.y
    w.drawText("FROM", x: leftX, size: 8, bold: true, color: w.accent)
    w.drawText(doc.showPrices ? "BILL TO" : "SHIP TO", x: rightX, size: 8, bold: true, color: w.accent)
    w.y = blockTop - 18
    let fromLines = doc.from.flatMap { w.wrapHard($0, size: 10, maxWidth: 240) }
    let toLines = doc.to.flatMap { w.wrapHard($0, size: 10, maxWidth: 220) }
    let fromStart = w.y
    for entry in fromLines {
        if w.y < margin + 40 { w.newPage() }
        w.drawText(entry, x: leftX, size: 10)
        w.y -= 13
    }
    let fromEnd = w.y
    w.y = fromStart
    for entry in toLines {
        if w.y < margin + 40 { w.newPage() }
        w.drawText(entry, x: rightX, size: 10)
        w.y -= 13
    }
    w.y = min(fromEnd, w.y) - 12

    if w.y < margin + 120 { w.newPage() }
    struct Col { let label: String; let x: CGFloat; let w: CGFloat }
    let columns: [Col] = doc.showPrices
        ? [Col(label: "Description", x: margin, w: 250), Col(label: "Qty", x: 320, w: 40),
           Col(label: "Rate", x: 380, w: 70), Col(label: "Tax %", x: 460, w: 45), Col(label: "Amount", x: 500, w: 48)]
        : [Col(label: "Description", x: margin, w: 330), Col(label: "Qty", x: 400, w: 60), Col(label: "Note", x: 470, w: 80)]
    w.ctx.setFillColor(w.headerBg)
    w.ctx.fill(CGRect(x: margin, y: w.y - 6, width: width - margin * 2, height: 22))
    for col in columns { w.drawText(col.label, x: col.x, size: 9, bold: true) }
    // drawText drew at w.y; labels baseline matches header top area in web (y+1).
    w.y -= 28

    for item in doc.items {
        if w.y < margin + 90 { w.newPage(); w.y = w.height - margin - 20 }
        let descLines = w.wrapHard(item.description, size: 10, maxWidth: columns[0].w - 6)
        w.drawText(descLines.first ?? "Item", x: margin, size: 10)
        w.drawText(bsDisplayQty(item.quantity), x: columns[1].x, size: 10)
        if doc.showPrices {
            w.drawText(bsMoney(item.rate, doc.currency), x: 380, size: 10)
            w.drawText("\(bsDisplayQty(item.taxPercent))%", x: 460, size: 10)
            w.drawText(bsMoney(item.quantity * item.rate, doc.currency), x: 500, size: 9)
        }
        w.y -= 16
        for extra in descLines.dropFirst() {
            w.drawText(extra, x: margin, size: 8, color: w.muted)
            w.y -= 12
        }
    }
    w.hLine(at: w.y)
    w.y -= 16

    if doc.showPrices {
        func row(_ label: String, _ value: Double, strong: Bool = false) {
            if w.y < margin + 40 { w.newPage() }
            w.drawText(label, x: 350, size: strong ? 12 : 10, bold: strong, color: strong ? w.accent : w.muted)
            w.drawText(bsMoney(value, doc.currency), x: 500, size: strong ? 12 : 10, bold: strong)
            w.y -= strong ? 22 : 16
        }
        row("Subtotal", doc.subtotal)
        if doc.discountPercent != 0 { row("Discount (\(bsDisplayQty(doc.discountPercent))%)", -doc.discount) }
        row("Tax", doc.tax)
        row("Total", doc.total, strong: true)
    }

    if !doc.notes.isEmpty {
        w.y -= 10
        w.text("NOTES", x: margin, size: 9, bold: true, color: w.accent, gap: 12)
        for entry in w.wrapHard(doc.notes, size: 10, maxWidth: width - margin * 2) {
            w.text(entry, x: margin, size: 10, gap: 3)
        }
    }

    w.drawFooter(doc)
    w.endPage()
    w.ctx.closePDF()

    let length = CFDataGetLength(mutableData)
    guard length > 0, let ptr = CFDataGetBytePtr(mutableData) else {
        throw EngineError.ioFailure(message: "Generated PDF was empty.")
    }
    return Data(bytes: ptr, count: length)
}

/// JS `String(quantity)` cell text: integers without ".0".
func bsDisplayQty(_ v: Double) -> String {
    if v == floor(v) && abs(v) < 9.0e15 { return String(Int64(v)) }
    return String(v)
}

// MARK: - Engine (10 invoice-family slugs)

public struct InvoicePDFEngine: ToolEngine {
    public let slug: String
    public init(slug: String) { self.slug = slug }

    static let titles: [String: (title: String, showPrices: Bool)] = [
        "bill-generator": ("Bill", true),
        "credit-note": ("Credit Note", true),
        "expense-report": ("Expense Report", false),
        "invoice-generator": ("Invoice", true),
        "invoice-hours": ("Invoice", true),
        "packing-slip": ("Packing Slip", false),
        "proforma-invoice": ("Proforma Invoice", true),
        "purchase-order": ("Purchase Order", false),
        "quote-generator": ("Quote / Estimate", true),
        "receipt-generator": ("Receipt", true),
    ]

    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled { throw EngineError.cancelled }
        let o = input.options
        // Web invoice-generator dispatches on `kind`; alias slugs resolve to themselves.
        let kind = bsStr(o, "kind", "")
        let effective = Self.titles[kind] != nil ? kind : slug
        guard let spec = Self.titles[effective] else {
            throw EngineError.unsupported(slug: input.slug, reason: "This document type is not available in the native app yet.")
        }
        await progress.report(0.5, "Laying out PDF")
        let doc = bsDocOptions(o, title: spec.title, showPrices: spec.showPrices, slug: effective)
        let data = try bsBuildPDF(doc, slug: effective)
        await progress.report(1, "PDF ready")
        let file = NamedBytes(name: "\(effective).pdf", data: data, typeIdentifier: "com.adobe.pdf")
        var lines = [
            "Title: \(doc.title)",
            "Reference: \(doc.reference)",
            "Items: \(doc.items.count)",
        ]
        if doc.showPrices {
            lines.append("Subtotal: \(bsMoney(doc.subtotal, doc.currency))")
            if doc.discountPercent != 0 { lines.append("Discount: \(bsMoney(-doc.discount, doc.currency))") }
            lines.append("Tax: \(bsMoney(doc.tax, doc.currency))")
            lines.append("Total: \(bsMoney(doc.total, doc.currency))")
        }
        lines.append("Bytes: \(data.count)")
        let text = lines.joined(separator: "\n")
        var metadata: [String: MetadataValue] = [
            "title": .string(doc.title),
            "reference": .string(doc.reference),
            "items": .number(Double(doc.items.count)),
            "bytes": .number(Double(data.count)),
        ]
        if doc.showPrices { metadata["total"] = .number(doc.total) }
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .pdf, data: data, mime: "application/pdf", caption: doc.title),
            files: [file],
            metadata: metadata
        )
    }
}
