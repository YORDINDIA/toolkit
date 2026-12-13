import Foundation
import XCTest
import PDFKit
import CoreText
import CoreGraphics
import ImageIO
@testable import ToolKitCore

final class PdfPagesTestTextPage: PDFPage {
    var text: String?
    override func bounds(for box: PDFDisplayBox) -> CGRect {
        if box == .mediaBox || box == .cropBox {
            return CGRect(x: 0, y: 0, width: 612, height: 792)
        }
        return super.bounds(for: box)
    }
    override func draw(with box: PDFDisplayBox, to context: CGContext) {
        guard let text else { return }
        let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        context.saveGState()
        context.translateBy(x: 72, y: 650)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

final class PdfPagesTests: XCTestCase {
    private var engines: [String: any ToolEngine] { PdfPagesPackage.engines() }

    // MARK: Fixtures

    private func makePDF(texts: [String?]) -> Data {
        let doc = PDFDocument()
        for text in texts {
            let page = PdfPagesTestTextPage()
            page.text = text
            doc.insert(page, at: doc.pageCount)
        }
        return doc.dataRepresentation()!
    }

    private func threePagePDF() -> Data {
        makePDF(texts: ["AlphaOne", "BetaTwo", "GammaThree"])
    }

    private func named(_ data: Data, _ name: String = "sample.pdf") -> NamedBytes {
        NamedBytes(name: name, data: data, typeIdentifier: "com.adobe.pdf")
    }

    private func run(_ slug: String, files: [NamedBytes], options: [String: OptionValue] = [:]) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine for \(slug)")
        return try await engine.run(ToolInput(slug: slug, files: files, options: OptionBag(values: options)))
    }

    private func openPDF(_ output: ToolOutput, fileIndex: Int = 0) throws -> PDFDocument {
        let file = try XCTUnwrap(output.files[fileIndex])
        return try XCTUnwrap(PDFDocument(data: file.data), "output is not a readable PDF")
    }

    private func pageText(_ doc: PDFDocument, _ index: Int) -> String {
        doc.page(at: index)?.string ?? ""
    }

    private func decodeImage(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return (image.width, image.height)
    }

    private func lockedPDF() -> Data {
        let doc = PDFDocument(data: threePagePDF())!
        let options: [PDFDocumentWriteOption: Any] = [
            .userPasswordOption: "userpw",
            .ownerPasswordOption: "ownerpw",
            .accessPermissionsOption: 0,
        ]
        return doc.dataRepresentation(options: options)!
    }

    // MARK: Factory

    func testFactoryKeySetIs32() {
        XCTAssertEqual(engines.count, 32)
        let expected: Set<String> = [
            "pdf-add-date", "pdf-bates", "pdf-header-footer", "pdf-page-numbers", "pdf-watermark",
            "pdf-compress",
            "pdf-booklet", "pdf-interleave", "pdf-merge", "pdf-n-up",
            "pdf-presentation",
            "pdf-crop", "pdf-delete-blank", "pdf-delete-pages", "pdf-duplicate",
            "pdf-extract", "pdf-extract-odd-even", "pdf-margins", "pdf-reorder",
            "pdf-resize", "pdf-split", "pdf-rotate", "pdf-reverse",
            "pdf-flatten", "pdf-organizer",
            "pdf-images", "pdf-screenshot", "pdf-to-images", "pdf-to-jpg", "pdf-to-png", "pdf-to-webp",
            "pdf-to-html",
        ]
        XCTAssertEqual(Set(engines.keys), expected)
    }

    // MARK: Annotate family

    func testPDFAddDate() async throws {
        let out = try await run("pdf-add-date", files: [named(threePagePDF())], options: ["date": .string("2026-01-02")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertTrue(pageText(doc, 0).contains("2026-01-02"), pageText(doc, 0))
    }

    func testPDFBates() async throws {
        let out = try await run("pdf-bates", files: [named(threePagePDF())])
        let doc = try openPDF(out)
        XCTAssertTrue(pageText(doc, 0).contains("BATES-000001"), pageText(doc, 0))
        XCTAssertTrue(pageText(doc, 2).contains("BATES-000003"), pageText(doc, 2))
    }

    func testPDFHeaderFooter() async throws {
        let out = try await run("pdf-header-footer", files: [named(threePagePDF())], options: ["header": .string("Confidential"), "footer": .string("Internal")])
        let doc = try openPDF(out)
        XCTAssertTrue(pageText(doc, 0).contains("Confidential"), pageText(doc, 0))
    }

    func testPDFPageNumbers() async throws {
        let out = try await run("pdf-page-numbers", files: [named(threePagePDF())], options: ["format": .string("Page 1 of N")])
        let doc = try openPDF(out)
        XCTAssertTrue(pageText(doc, 0).contains("Page 1 of 3"), pageText(doc, 0))
        XCTAssertTrue(pageText(doc, 2).contains("Page 3 of 3"), pageText(doc, 2))
    }

    func testPDFWatermark() async throws {
        let out = try await run("pdf-watermark", files: [named(threePagePDF())], options: ["text": .string("DRAFTXYZ")])
        let doc = try openPDF(out)
        XCTAssertTrue(pageText(doc, 0).contains("DRAFTXYZ"), pageText(doc, 0))
        XCTAssertFalse(try XCTUnwrap(out.files.first?.data) == threePagePDF())
    }

    // MARK: Compress

    func testPDFCompressStructure() async throws {
        let input = threePagePDF()
        let out = try await run("pdf-compress", files: [named(input)])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertEqual(out.metadata["mode"], .string("structure"))
        XCTAssertNotNil(out.metadata["percent"])
    }

    func testPDFCompressRasterize() async throws {
        let out = try await run("pdf-compress", files: [named(threePagePDF())], options: ["mode": .string("rasterize"), "dpi": .number(72)])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertEqual(out.metadata["mode"], .string("rasterize"))
    }

    // MARK: Merge family

    func testPDFMerge() async throws {
        let a = makePDF(texts: ["AlphaOne", "BetaTwo"])
        let b = makePDF(texts: ["GammaThree"])
        let out = try await run("pdf-merge", files: [named(a, "a.pdf"), named(b, "b.pdf")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertTrue(pageText(doc, 0).contains("AlphaOne"))
        XCTAssertTrue(pageText(doc, 2).contains("GammaThree"))
    }

    func testPDFInterleave() async throws {
        let a = makePDF(texts: ["AlphaOne", "BetaTwo"])
        let b = makePDF(texts: ["GammaThree"])
        let out = try await run("pdf-interleave", files: [named(a, "a.pdf"), named(b, "b.pdf")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertTrue(pageText(doc, 0).contains("AlphaOne"), pageText(doc, 0))
        XCTAssertTrue(pageText(doc, 1).contains("GammaThree"), pageText(doc, 1))
        XCTAssertTrue(pageText(doc, 2).contains("BetaTwo"), pageText(doc, 2))
    }

    func testPDFBooklet() async throws {
        let input = makePDF(texts: ["AlphaOne", "BetaTwo", "GammaThree", "DeltaFour"])
        let out = try await run("pdf-booklet", files: [named(input)])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 2)
        let all = (0..<doc.pageCount).map { pageText(doc, $0) }.joined(separator: " ")
        XCTAssertTrue(all.contains("AlphaOne"))
        XCTAssertTrue(all.contains("DeltaFour"))
    }

    func testPDFNUp() async throws {
        let input = makePDF(texts: ["AlphaOne", "BetaTwo", "GammaThree", "DeltaFour"])
        let out = try await run("pdf-n-up", files: [named(input)], options: ["perSheet": .number(4)])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 1)
        let box = doc.page(at: 0)!.bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 1224, accuracy: 1)
        XCTAssertEqual(box.height, 1584, accuracy: 1)
    }

    // MARK: Presentation

    func testPDFPresentation() async throws {
        let out = try await run("pdf-presentation", files: [named(threePagePDF())], options: ["dpi": .number(72)])
        XCTAssertEqual(out.metadata["slides"], .number(3))
        let html = String(decoding: try XCTUnwrap(out.files.first?.data), as: UTF8.self)
        XCTAssertTrue(html.contains("data:image/jpeg;base64,"))
        XCTAssertTrue(html.contains("1 / 3"))
    }

    // MARK: Split family

    func testPDFCrop() async throws {
        let out = try await run("pdf-crop", files: [named(threePagePDF())], options: ["left": .number(36), "right": .number(36), "top": .number(36), "bottom": .number(36)])
        let doc = try openPDF(out)
        let box = doc.page(at: 0)!.bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 540, accuracy: 1)
        XCTAssertEqual(box.height, 720, accuracy: 1)
    }

    func testPDFDeleteBlank() async throws {
        let input = makePDF(texts: ["AlphaOne", nil, "GammaThree"])
        let out = try await run("pdf-delete-blank", files: [named(input)])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 2)
        XCTAssertTrue(pageText(doc, 0).contains("AlphaOne"))
        XCTAssertTrue(pageText(doc, 1).contains("GammaThree"))
    }

    func testPDFDeletePages() async throws {
        let out = try await run("pdf-delete-pages", files: [named(threePagePDF())], options: ["pages": .string("2")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 2)
        XCTAssertFalse(pageText(doc, 0).contains("BetaTwo"))
        XCTAssertTrue(pageText(doc, 1).contains("GammaThree"))
    }

    func testPDFDuplicate() async throws {
        let out = try await run("pdf-duplicate", files: [named(threePagePDF())], options: ["pages": .string("2")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 4)
        XCTAssertTrue(pageText(doc, 1).contains("BetaTwo"), pageText(doc, 1))
        XCTAssertTrue(pageText(doc, 2).contains("BetaTwo"), pageText(doc, 2))
    }

    func testPDFExtract() async throws {
        let out = try await run("pdf-extract", files: [named(threePagePDF())], options: ["pages": .string("2-3")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 2)
        XCTAssertTrue(pageText(doc, 0).contains("BetaTwo"))
        XCTAssertTrue(pageText(doc, 1).contains("GammaThree"))
    }

    func testPDFExtractOddEven() async throws {
        let out = try await run("pdf-extract-odd-even", files: [named(threePagePDF())], options: ["which": .string("odd")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 2)
        XCTAssertTrue(pageText(doc, 0).contains("AlphaOne"))
        XCTAssertTrue(pageText(doc, 1).contains("GammaThree"))
    }

    func testPDFMargins() async throws {
        let out = try await run("pdf-margins", files: [named(threePagePDF())], options: ["margin": .number(36)])
        let doc = try openPDF(out)
        let box = doc.page(at: 0)!.bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 684, accuracy: 1)
        XCTAssertEqual(box.height, 864, accuracy: 1)
    }

    func testPDFReorder() async throws {
        let out = try await run("pdf-reorder", files: [named(threePagePDF())], options: ["order": .string("3,1,2")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertTrue(pageText(doc, 0).contains("GammaThree"), pageText(doc, 0))
    }

    func testPDFResize() async throws {
        let out = try await run("pdf-resize", files: [named(threePagePDF())], options: ["paper": .string("A4")])
        let doc = try openPDF(out)
        let box = doc.page(at: 0)!.bounds(for: .mediaBox)
        XCTAssertEqual(box.width, 595.28, accuracy: 1)
        XCTAssertEqual(box.height, 841.89, accuracy: 1)
    }

    func testPDFSplitRanges() async throws {
        let out = try await run("pdf-split", files: [named(threePagePDF())], options: ["pages": .string("1-2")])
        XCTAssertEqual(out.files.count, 1)
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 2)
    }

    func testPDFSplitEach() async throws {
        let out = try await run("pdf-split", files: [named(threePagePDF())], options: ["mode": .string("each")])
        XCTAssertEqual(out.files.count, 3)
        for i in 0..<3 {
            XCTAssertEqual(try openPDF(out, fileIndex: i).pageCount, 1)
        }
    }

    func testPDFRotate() async throws {
        let out = try await run("pdf-rotate", files: [named(threePagePDF())], options: ["degrees": .number(90), "pages": .string("2")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.page(at: 0)?.rotation, 0)
        XCTAssertEqual(doc.page(at: 1)?.rotation, 90)
    }

    func testPDFReverse() async throws {
        let out = try await run("pdf-reverse", files: [named(threePagePDF())])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertTrue(pageText(doc, 0).contains("GammaThree"), pageText(doc, 0))
    }

    // MARK: Studio family

    func testPDFFlatten() async throws {
        let out = try await run("pdf-flatten", files: [named(threePagePDF())])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertTrue(pageText(doc, 0).contains("AlphaOne"))
        XCTAssertEqual(out.metadata["fields"], .number(0))
    }

    func testPDFOrganizer() async throws {
        let out = try await run("pdf-organizer", files: [named(threePagePDF())], options: ["op": .string("reorder"), "order": .string("2,1,3")])
        let doc = try openPDF(out)
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertTrue(pageText(doc, 0).contains("BetaTwo"), pageText(doc, 0))
    }

    // MARK: Render family

    func testPDFToImages() async throws {
        let out = try await run("pdf-to-images", files: [named(threePagePDF())], options: ["dpi": .number(72)])
        XCTAssertEqual(out.files.count, 3)
        let size = try XCTUnwrap(decodeImage(out.files[0].data))
        XCTAssertEqual(size.width, 612, accuracy: 2)
        XCTAssertEqual(size.height, 792, accuracy: 2)
    }

    func testPDFToPNG() async throws {
        let out = try await run("pdf-to-png", files: [named(threePagePDF())], options: ["dpi": .number(72)])
        XCTAssertEqual(out.files.count, 3)
        XCTAssertTrue(out.files[0].name.hasSuffix(".png"))
        XCTAssertNotNil(decodeImage(out.files[0].data))
    }

    func testPDFToJPG() async throws {
        let out = try await run("pdf-to-jpg", files: [named(threePagePDF())], options: ["dpi": .number(72)])
        XCTAssertEqual(out.files.count, 3)
        XCTAssertTrue(out.files[0].name.hasSuffix(".jpg"))
        let size = try XCTUnwrap(decodeImage(out.files[0].data))
        XCTAssertEqual(size.width, 612, accuracy: 2)
    }

    func testPDFImages() async throws {
        let out = try await run("pdf-images", files: [named(threePagePDF())], options: ["dpi": .number(72)])
        XCTAssertEqual(out.files.count, 3)
        XCTAssertNotNil(decodeImage(out.files[0].data))
    }

    func testPDFScreenshot() async throws {
        let out = try await run("pdf-screenshot", files: [named(threePagePDF())], options: ["width": .number(100), "height": .number(80), "scale": .number(2)])
        XCTAssertEqual(out.files.count, 1)
        let size = try XCTUnwrap(decodeImage(out.files[0].data))
        XCTAssertEqual(size.width, 200)
        XCTAssertEqual(size.height, 160)
    }

    func testPDFToWebPUnsupported() async throws {
        do {
            _ = try await run("pdf-to-webp", files: [named(threePagePDF())])
            XCTFail("expected unsupported error")
        } catch let error as EngineError {
            guard case .unsupported(let slug, let reason) = error else {
                return XCTFail("expected unsupported, got \(error)")
            }
            XCTAssertEqual(slug, "pdf-to-webp")
            XCTAssertTrue(reason.contains("codec"), reason)
        }
    }

    // MARK: To HTML

    func testPDFToHTML() async throws {
        let out = try await run("pdf-to-html", files: [named(threePagePDF())])
        let html = String(decoding: try XCTUnwrap(out.files.first?.data), as: UTF8.self)
        XCTAssertTrue(html.contains("AlphaOne"), html)
        XCTAssertTrue(html.contains("data-page=\"2\""))
        XCTAssertEqual(out.metadata["pages"], .number(3))
    }

    // MARK: Errors

    func testNonPDFBytesRejected() async throws {
        do {
            _ = try await run("pdf-merge", files: [named(Data("not a pdf".utf8), "bad.pdf")])
            XCTFail("expected invalidInput")
        } catch let error as EngineError {
            XCTAssertEqual(error, .invalidInput(slug: "pdf-merge", message: "This PDF could not be processed."))
        }
    }

    func testLockedPDFRejectedWithoutPassword() async throws {
        do {
            _ = try await run("pdf-extract", files: [named(lockedPDF())], options: ["pages": .string("1")])
            XCTFail("expected invalidInput")
        } catch let error as EngineError {
            XCTAssertEqual(error, .invalidInput(slug: "pdf-extract", message: "This PDF is password-protected."))
        }
    }

    func testLockedPDFOpensWithPassword() async throws {
        let out = try await run("pdf-extract", files: [named(lockedPDF())], options: ["pages": .string("1"), "password": .string("userpw")])
        XCTAssertEqual(try openPDF(out).pageCount, 1)
    }

    func testBadRangeRejected() async throws {
        do {
            _ = try await run("pdf-extract", files: [named(threePagePDF())], options: ["pages": .string("banana")])
            XCTFail("expected invalidInput")
        } catch let error as EngineError {
            XCTAssertEqual(error, .invalidInput(slug: "pdf-extract", message: "Invalid page range: banana"))
        }
    }

    func testTooManyPagesRejected() async throws {
        let doc = PDFDocument()
        for _ in 0..<501 {
            let page = PDFPage()
            page.setBounds(CGRect(x: 0, y: 0, width: 200, height: 200), for: .mediaBox)
            doc.insert(page, at: doc.pageCount)
        }
        let data = doc.dataRepresentation()!
        do {
            _ = try await run("pdf-extract", files: [named(data)])
            XCTFail("expected tooLarge")
        } catch let error as EngineError {
            guard case .tooLarge(let slug, _) = error else {
                return XCTFail("expected tooLarge, got \(error)")
            }
            XCTAssertEqual(slug, "pdf-extract")
        }
    }
}
