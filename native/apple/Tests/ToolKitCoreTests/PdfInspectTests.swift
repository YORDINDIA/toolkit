import Foundation
import XCTest
import PDFKit
import CoreGraphics
import Compression
@testable import ToolKitCore

final class PdfInspectTests: XCTestCase {
    let engines = PdfInspectPackage.engines()

    // MARK: helpers

    func runEngine(_ slug: String, options: [String: OptionValue] = [:], text: String? = nil, files: [NamedBytes] = []) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine \(slug)")
        return try await engine.run(ToolInput(slug: slug, text: text, files: files, options: OptionBag(values: options)))
    }

    func pdfFile(_ name: String, _ data: Data) -> NamedBytes { NamedBytes(name: name, data: data, typeIdentifier: "com.adobe.pdf") }

    func makeTextPDF(pages: [String], title: String? = nil) throws -> Data {
        let md = NSMutableData()
        let consumer = CGDataConsumer(data: md)!
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        var ctx: CGContext? = CGContext(consumer: consumer, mediaBox: &box, nil)
        var c: CGContext? = ctx
        for text in pages {
            c!.beginPDFPage(nil)
            c!.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            c!.fill(box)
            let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
            let fontB = CTFontCreateWithName("Helvetica-Bold" as CFString, 12, nil)
            _ = fontB
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: CGColor(red: 0, green: 0, blue: 0, alpha: 1)]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            c!.textMatrix = .identity
            c!.textPosition = CGPoint(x: 60, y: 700)
            CTLineDraw(line, c!)
            c!.endPDFPage()
        }
        c = nil
        ctx = nil
        var data = md as Data
        if let title {
            let doc = try XCTUnwrap(PDFDocument(data: data))
            doc.documentAttributes = [PDFDocumentAttribute(rawValue: "Title"): title, PDFDocumentAttribute(rawValue: "Author"): "Tester"]
            data = try XCTUnwrap(doc.dataRepresentation())
        }
        return data
    }

    func makePNG(width: Int = 8, height: Int = 6) -> Data {
        var rgba = [UInt8]()
        for _ in 0..<(width * height) { rgba += [255, 0, 0, 255] }
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                             provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let md = NSMutableData()
        let dest = CGImageDestinationCreateWithData(md, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        _ = CGImageDestinationFinalize(dest)
        return md as Data
    }

    func zipData(entries: [(name: String, data: Data)], method: UInt16, deflate: Bool) -> Data {
        func u16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
        func u32(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)] }
        var out = [UInt8]()
        var central = [UInt8]()
        for e in entries {
            let nameBytes = [UInt8](e.name.utf8)
            var payload = [UInt8](e.data)
            if deflate {
                var dst = [UInt8](repeating: 0, count: e.data.count + 1024)
                var scratch = [UInt8](repeating: 0, count: compression_encode_scratch_buffer_size(COMPRESSION_ZLIB))
                let src = payload
                let n = dst.withUnsafeMutableBufferPointer { dp in src.withUnsafeBufferPointer { sp in scratch.withUnsafeMutableBufferPointer { sc in
                    compression_encode_buffer(dp.baseAddress!, dp.count, sp.baseAddress!, sp.count, sc.baseAddress, COMPRESSION_ZLIB)
                } } }
                payload = Array(dst.prefix(n))
            }
            let offset = out.count
            out += [0x50, 0x4B, 0x03, 0x04] + u16(20) + u16(0) + u16(Int(method)) + u16(0) + u16(0)
                + u32(0) + u32(payload.count) + u32(e.data.count) + u16(nameBytes.count) + u16(0)
            out += nameBytes + payload
            central += [0x50, 0x4B, 0x01, 0x02] + u16(20) + u16(20) + u16(0) + u16(Int(method)) + u16(0) + u16(0)
                + u32(0) + u32(payload.count) + u32(e.data.count) + u16(nameBytes.count) + u16(0) + u16(0)
                + u16(0) + u16(0) + u32(0) + u32(offset)
            central += nameBytes
        }
        let cdOffset = out.count
        out += central
        out += [0x50, 0x4B, 0x05, 0x06] + u16(0) + u16(0) + u16(entries.count) + u16(entries.count)
            + u32(central.count) + u32(cdOffset) + u16(0)
        return Data(out)
    }

    func docxFixture(deflate: Bool) -> Data {
        let xml = "<?xml version=\"1.0\"?><w:document xmlns:w=\"urn:x\"><w:body>"
            + "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr><w:r><w:t>Quarterly Title</w:t></w:r></w:p>"
            + "<w:p><w:r><w:t>Hello from docx body text</w:t></w:r></w:p>"
            + "</w:body></w:document>"
        return zipData(entries: [("word/document.xml", Data(xml.utf8))], method: deflate ? 8 : 0, deflate: deflate)
    }

    func pptxFixture(deflate: Bool) -> Data {
        let s1 = "<?xml version=\"1.0\"?><p:sld xmlns:p=\"urn:p\" xmlns:a=\"urn:a\"><p:cSld><p:spTree>"
            + "<p:sp><p:txBody><a:p><a:r><a:t>First slide headline</a:t></a:r></a:p></p:txBody></p:sp>"
            + "</p:spTree></p:cSld></p:sld>"
        return zipData(entries: [("ppt/slides/slide1.xml", Data(s1.utf8))], method: deflate ? 8 : 0, deflate: deflate)
    }

    func reopen(_ data: Data, _ file: String = "test") throws -> PDFDocument {
        try XCTUnwrap(PDFDocument(data: data), "output PDF does not reopen: \(file)")
    }

    func outPDF(_ out: ToolOutput) throws -> (PDFDocument, Data) {
        let f = try XCTUnwrap(out.files.first, "no output file; text=\(out.text ?? "") notice=\(out.notice ?? "")")
        return (try reopen(f.data, f.name), f.data)
    }

    func textOf(_ doc: PDFDocument) -> String {
        (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
    }

    // MARK: factory

    func testFactoryCovers29Slugs() {
        let expected: Set<String> = ["images-to-pdf", "pdf-annotate", "pdf-sign", "pdf-compare",
            "pdf-attachments", "pdf-color-space", "pdf-fonts", "pdf-inspector", "pdf-page-counter",
            "pdf-page-dimensions", "pdf-remove-metadata", "pdf-size-analyzer", "pdf-structure", "pdf-version",
            "pdf-redact", "pdf-editor", "pdf-studio", "pdf-viewer", "pdf-to-text", "pdf-word-counter",
            "pdf-change-password", "pdf-protect", "pdf-restrict", "pdf-unlock",
            "docx-to-pdf", "html-to-pdf", "markdown-to-pdf", "pptx-to-pdf", "text-to-pdf"]
        XCTAssertEqual(expected.count, 29)
        XCTAssertEqual(Set(engines.keys), expected)
    }

    // MARK: images / annotate / sign / compare

    func testImagesToPdf() async throws {
        let png = makePNG(width: 8, height: 6)
        let out = try await runEngine("images-to-pdf", files: [NamedBytes(name: "a.png", data: png, typeIdentifier: "public.png")])
        let (doc, _) = try outPDF(out)
        XCTAssertEqual(doc.pageCount, 1)
        let box = try XCTUnwrap(doc.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 8, accuracy: 1)
        XCTAssertEqual(box.height, 6, accuracy: 1)
    }

    func testAnnotateNoteAndSign() async throws {
        let pdf = try makeTextPDF(pages: ["Base page text"])
        let ann = try await runEngine("pdf-annotate",
                                      options: ["text": .string("Review note here"), "x": .number(60), "y": .number(80)],
                                      files: [pdfFile("base.pdf", pdf)])
        let (annDoc, _) = try outPDF(ann)
        XCTAssertTrue(textOf(annDoc).contains("Review note here"), "annotated text missing: \(textOf(annDoc))")

        let sign = try await runEngine("pdf-sign",
                                       options: ["name": .string("Ada Lovelace"), "x": .number(60), "y": .number(80)],
                                       files: [pdfFile("base.pdf", pdf)])
        let (signDoc, _) = try outPDF(sign)
        XCTAssertTrue(textOf(signDoc).contains("Ada Lovelace"), "signature text missing: \(textOf(signDoc))")
        XCTAssertTrue(sign.notice?.contains("not a cryptographic") == true)
    }

    func testCompareTextDiff() async throws {
        let a = try makeTextPDF(pages: ["Alpha bravo charlie", "Same second page"])
        let b = try makeTextPDF(pages: ["Alpha delta charlie", "Same second page"])
        let out = try await runEngine("pdf-compare", files: [pdfFile("a.pdf", a), pdfFile("b.pdf", b)])
        XCTAssertTrue(out.text?.contains("| 1 |") == true, out.text ?? "")
        XCTAssertTrue(out.text?.contains("changed") == true)
        XCTAssertTrue(out.text?.contains("identical") == true)
        guard case .number(let changed)? = out.metadata["changed"] else { return XCTFail("changed metadata") }
        XCTAssertEqual(changed, 1)
    }

    // MARK: inspector family

    func testInspectorFamily() async throws {
        let pdf = try makeTextPDF(pages: ["Inspector body text"], title: "My Title")
        let f = [pdfFile("doc.pdf", pdf)]

        let counter = try await runEngine("pdf-page-counter", files: f)
        XCTAssertTrue(counter.text?.contains("Pages: 1") == true, counter.text ?? "")

        let dims = try await runEngine("pdf-page-dimensions", files: f)
        XCTAssertTrue(dims.text?.contains("612") == true, dims.text ?? "")

        let version = try await runEngine("pdf-version", files: f)
        XCTAssertTrue(version.text?.contains("version:") == true, version.text ?? "")

        let structure = try await runEngine("pdf-structure", files: f)
        XCTAssertTrue(structure.text?.contains("\"pages\":1") == true, structure.text ?? "")
        XCTAssertTrue(structure.text?.contains("\"version\"") == true)

        let fonts = try await runEngine("pdf-fonts", files: f)
        XCTAssertTrue(fonts.text?.contains("Helvetica") == true, "fonts output: \(fonts.text ?? "")")

        let colors = try await runEngine("pdf-color-space", files: f)
        XCTAssertNotNil(colors.text)

        let size = try await runEngine("pdf-size-analyzer", files: f)
        XCTAssertTrue(size.text?.contains("Total file") == true, size.text ?? "")

        let attachments = try await runEngine("pdf-attachments", files: f)
        XCTAssertTrue(attachments.text?.contains("No embedded file attachments") == true, attachments.text ?? "")

        let inspector = try await runEngine("pdf-inspector", files: f)
        XCTAssertTrue(inspector.text?.contains("Title") == true, inspector.text ?? "")

        let stripped = try await runEngine("pdf-remove-metadata", files: f)
        let (strippedDoc, _) = try outPDF(stripped)
        let title = (strippedDoc.documentAttributes?[PDFDocumentAttribute(rawValue: "Title")] as? String) ?? ""
        let author = (strippedDoc.documentAttributes?[PDFDocumentAttribute(rawValue: "Author")] as? String) ?? ""
        XCTAssertTrue(title.isEmpty && author.isEmpty, "metadata not stripped: title=\(title) author=\(author)")
    }

    // MARK: text extraction

    func testPdfToTextAndWordCounter() async throws {
        let pdf = try makeTextPDF(pages: ["Hello brave new world.", "Second page here"])
        let f = [pdfFile("doc.pdf", pdf)]
        let text = try await runEngine("pdf-to-text", files: f)
        XCTAssertTrue(text.text?.contains("Hello brave new world") == true, text.text ?? "")
        XCTAssertTrue(text.text?.contains("--- Page 2 ---") == true, text.text ?? "")

        let wc = try await runEngine("pdf-word-counter", files: f)
        XCTAssertTrue(wc.text?.contains("Words: 7") == true, wc.text ?? "")
        XCTAssertTrue(wc.text?.contains("Characters:") == true)
    }

    // MARK: redact

    func testRedactRemovesText() async throws {
        let pdf = try makeTextPDF(pages: ["Public hello SECRETXYZ world"])
        let regions = "[{\"page\":1,\"x\":40,\"y\":690,\"width\":400,\"height\":30}]"
        let out = try await runEngine("pdf-redact", options: ["regions": .string(regions)],
                                      files: [pdfFile("doc.pdf", pdf)])
        let (doc, _) = try outPDF(out)
        let extracted = textOf(doc)
        XCTAssertFalse(extracted.contains("SECRETXYZ"), "redacted string still extractable: \(extracted)")
        XCTAssertFalse(extracted.contains("Public hello"), "rasterized output must have no text layer: \(extracted)")
        guard case .number(let regionCount)? = out.metadata["regions"] else { return XCTFail("regions metadata") }
        XCTAssertEqual(regionCount, 1)
    }

    func testRedactSearchMode() async throws {
        let pdf = try makeTextPDF(pages: ["Findable needle here"])
        let out = try await runEngine("pdf-redact", options: ["mode": .string("search"), "find": .string("needle")],
                                      files: [pdfFile("doc.pdf", pdf)])
        let (doc, _) = try outPDF(out)
        XCTAssertFalse(textOf(doc).contains("needle"))
    }

    // MARK: studio trio

    func testStudioEditorViewer() async throws {
        let pdf = try makeTextPDF(pages: ["Studio base text", "Second studio page"])
        let f = [pdfFile("doc.pdf", pdf)]

        let studio = try await runEngine("pdf-studio", files: f)
        let (studioDoc, _) = try outPDF(studio)
        XCTAssertEqual(studioDoc.pageCount, 2)
        XCTAssertTrue(textOf(studioDoc).contains("Studio base text"), textOf(studioDoc))

        let editor = try await runEngine("pdf-editor",
                                         options: ["watermark": .string("DRAFT")],
                                         files: f)
        let (editorDoc, _) = try outPDF(editor)
        XCTAssertEqual(editorDoc.pageCount, 2)
        XCTAssertTrue(textOf(editorDoc).contains("Studio base text"), textOf(editorDoc))

        let viewer = try await runEngine("pdf-viewer", files: f)
        XCTAssertTrue(viewer.text?.contains("Pages: 2") == true, viewer.text ?? "")
        XCTAssertEqual(viewer.files.count, 2)
        XCTAssertTrue(viewer.files.allSatisfy { $0.data.count > 0 && $0.name.hasSuffix(".png") })
    }

    func testStudioOrganizerCropUnsupported() async throws {
        let pdf = try makeTextPDF(pages: ["Crop me"])
        do {
            _ = try await runEngine("pdf-studio",
                                    options: ["mode": .string("organizer"), "op": .string("crop")],
                                    files: [pdfFile("doc.pdf", pdf)])
            XCTFail("expected unsupported error")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "unsupported")
        }
    }

    // MARK: security

    func testProtectRoundTripAndPermissions() async throws {
        let pdf = try makeTextPDF(pages: ["Protected body"])
        let out = try await runEngine("pdf-protect",
                                      options: ["password": .string("open123"), "ownerPassword": .string("owner123"),
                                                "allowPrinting": .bool(false), "allowCopying": .bool(true), "allowEditing": .bool(false)],
                                      files: [pdfFile("doc.pdf", pdf)])
        let (_, data) = try outPDF(out)
        let locked = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertTrue(locked.isLocked)

        let wrong = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertFalse(wrong.unlock(withPassword: "nope"))

        let user = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertTrue(user.unlock(withPassword: "open123"))
        XCTAssertEqual(user.permissionsStatus.rawValue, 1)
        XCTAssertFalse(user.allowsPrinting)
        XCTAssertTrue(user.allowsCopying)

        let owner = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertTrue(owner.unlock(withPassword: "owner123"))
        XCTAssertEqual(owner.permissionsStatus.rawValue, 2)
    }

    func testRestrictDefaultsAndOwner() async throws {
        let pdf = try makeTextPDF(pages: ["Restricted body"])
        let out = try await runEngine("pdf-restrict",
                                      options: ["ownerPassword": .string("boss123")],
                                      files: [pdfFile("doc.pdf", pdf)])
        let (_, data) = try outPDF(out)
        let opened = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertFalse(opened.isLocked, "restrict output should open without a password")
        XCTAssertTrue(opened.isEncrypted)
        XCTAssertFalse(opened.allowsCopying)
        XCTAssertFalse(opened.allowsPrinting)

        let owner = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertTrue(owner.unlock(withPassword: "boss123"))
        XCTAssertEqual(owner.permissionsStatus.rawValue, 2)
    }

    func testChangePasswordAndUnlock() async throws {
        let pdf = try makeTextPDF(pages: ["Change me body"])
        let prot = try await runEngine("pdf-protect", options: ["password": .string("old123")],
                                       files: [pdfFile("doc.pdf", pdf)])
        let protData = try XCTUnwrap(prot.files.first).data

        let changed = try await runEngine("pdf-change-password",
                                          options: ["currentPassword": .string("old123"), "password": .string("new123")],
                                          files: [pdfFile("doc.pdf", protData)])
        let changedData = try XCTUnwrap(changed.files.first).data
        let oldDoc = try XCTUnwrap(PDFDocument(data: changedData))
        XCTAssertFalse(oldDoc.unlock(withPassword: "old123"))
        let newDoc = try XCTUnwrap(PDFDocument(data: changedData))
        XCTAssertTrue(newDoc.unlock(withPassword: "new123"))

        let unlocked = try await runEngine("pdf-unlock",
                                           options: ["currentPassword": .string("new123")],
                                           files: [pdfFile("doc.pdf", changedData)])
        let (unlockedDoc, _) = try outPDF(unlocked)
        XCTAssertFalse(unlockedDoc.isEncrypted)
        XCTAssertTrue(textOf(unlockedDoc).contains("Change me body"), textOf(unlockedDoc))
    }

    func testSecurityErrors() async throws {
        let pdf = try makeTextPDF(pages: ["Error body"])
        // Locked input without password for a plain tool.
        let prot = try await runEngine("pdf-protect", options: ["password": .string("pw12345")],
                                       files: [pdfFile("doc.pdf", pdf)])
        let protData = try XCTUnwrap(prot.files.first).data
        do {
            _ = try await runEngine("pdf-to-text", files: [pdfFile("doc.pdf", protData)])
            XCTFail("expected invalidInput for locked PDF")
        } catch EngineError.invalidInput(_, let msg) {
            XCTAssertTrue(msg.contains("open password"), msg)
        }
        // Wrong current password.
        do {
            _ = try await runEngine("pdf-change-password",
                                    options: ["currentPassword": .string("wrong"), "password": .string("new123")],
                                    files: [pdfFile("doc.pdf", protData)])
            XCTFail("expected invalidInput for wrong password")
        } catch EngineError.invalidInput(_, let msg) {
            XCTAssertTrue(msg.contains("current password is wrong"), msg)
        }
        // Over-long password (>127 UTF-8 bytes).
        do {
            _ = try await runEngine("pdf-protect",
                                    options: ["password": .string(String(repeating: "a", count: 128))],
                                    files: [pdfFile("doc.pdf", pdf)])
            XCTFail("expected invalidInput for long password")
        } catch EngineError.invalidInput(_, let msg) {
            XCTAssertTrue(msg.contains("127 bytes"), msg)
        }
        // Missing password.
        do {
            _ = try await runEngine("pdf-protect", files: [pdfFile("doc.pdf", pdf)])
            XCTFail("expected invalidInput for missing password")
        } catch EngineError.invalidInput(_, let msg) {
            XCTAssertTrue(msg.contains("Enter a password"), msg)
        }
        // Non-PDF input.
        do {
            _ = try await runEngine("pdf-to-text", files: [NamedBytes(name: "x.pdf", data: Data("nope".utf8))])
            XCTFail("expected invalidInput for non-PDF")
        } catch EngineError.invalidInput(_, _) {}
    }

    // MARK: generation

    func testTextMarkdownHtmlToPdf() async throws {
        let text = try await runEngine("text-to-pdf", text: "Plain generated line one\nSecond plain line")
        let (textDoc, _) = try outPDF(text)
        let t = textOf(textDoc)
        XCTAssertTrue(t.contains("Plain generated line one") && t.contains("Second plain line"), t)

        let md = try await runEngine("markdown-to-pdf",
                                     text: "# Big Heading\n\nSome **bold** markdown text\n\n- first item")
        let (mdDoc, _) = try outPDF(md)
        let m = textOf(mdDoc)
        XCTAssertTrue(m.contains("Big Heading") && m.contains("Some bold markdown text") && m.contains("first item"), m)

        let html = try await runEngine("html-to-pdf",
                                       text: "<html><body><h1>Page Title</h1><p>Paragraph body words.</p><ul><li>listed item</li></ul></body></html>")
        let (htmlDoc, _) = try outPDF(html)
        let h = textOf(htmlDoc)
        XCTAssertTrue(h.contains("Page Title") && h.contains("Paragraph body words") && h.contains("listed item"), h)
    }

    func testRealRawDeflateDocxConverts() async throws {
        // Python zipfile with ZIP_DEFLATED: raw deflate (RFC 1951), no zlib header.
        // Word writes the same framing, so this guards real-world DOCX input.
        let b64 = "UEsDBBQAAAAIAKhNjV2mdky8XAAAAH4AAAARAAAAd29yZC9kb2N1bWVudC54bWyzsa/IzVEoSy0qzszPs1Uy1DNQsrezKbdKyU8u"
            + "zU3NK1EASucVW5XbKpUW5VlVKIHkkvJTKkF0AYgoAhEldkGpiTkK4flFKQogWRt9kBiILAKTBWASok8fYbgdAFBLAQIUAxQAAAAI"
            + "AKhNjV2mdky8XAAAAH4AAAARAAAAAAAAAAAAAACAAQAAAAB3b3JkL2RvY3VtZW50LnhtbFBLBQYAAAAAAQABAD8AAACLAAAAAAA="
        let data = try XCTUnwrap(Data(base64Encoded: b64))
        let out = try await runEngine("docx-to-pdf", files: [NamedBytes(name: "report.docx", data: data)])
        let (doc, _) = try outPDF(out)
        XCTAssertTrue(textOf(doc).contains("Real Word body"), textOf(doc))
    }

    func testInflateRejectsImpossibleSizes() {
        XCTAssertNil(PdfInspectZip.inflate([1, 2, 3], expected: 0))
        XCTAssertNil(PdfInspectZip.inflate([1, 2, 3], expected: PdfInspectZip.maxInflatedEntry + 1))
        XCTAssertNil(PdfInspectZip.inflate([], expected: 10))
    }

    func testDocxAndPptxToPdfStoreAndDeflate() async throws {
        for deflate in [false, true] {
            let docx = try await runEngine("docx-to-pdf", files: [NamedBytes(name: "report.docx", data: docxFixture(deflate: deflate))])
            let (docxDoc, _) = try outPDF(docx)
            let d = textOf(docxDoc)
            XCTAssertTrue(d.contains("Quarterly Title") && d.contains("Hello from docx body text"), "deflate=\(deflate): \(d)")

            let pptx = try await runEngine("pptx-to-pdf", files: [NamedBytes(name: "deck.pptx", data: pptxFixture(deflate: deflate))])
            let (pptxDoc, _) = try outPDF(pptx)
            let p = textOf(pptxDoc)
            XCTAssertTrue(p.contains("Slide 1") && p.contains("First slide headline"), "deflate=\(deflate): \(p)")
        }
    }
}
