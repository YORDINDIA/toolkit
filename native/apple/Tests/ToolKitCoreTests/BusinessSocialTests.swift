import Foundation
import PDFKit
import XCTest
@testable import ToolKitCore

final class BusinessSocialTests: XCTestCase {
    private var engines: [String: any ToolEngine] { BusinessSocialPackage.engines() }

    private func run(_ slug: String, text: String? = nil, options: [String: OptionValue] = [:]) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], slug)
        return try await engine.run(ToolInput(slug: slug, text: text, options: OptionBag(values: options)))
    }

    func testFactoryCovers25Slugs() {
        let expected: Set<String> = [
            "caption-formatter", "hashtag-formatter", "line-break-formatter", "thread-splitter",
            "break-even-calculator", "commission-calculator", "conversion-rate", "cpc-calculator",
            "cpm-calculator", "ctr-calculator", "markup-calculator", "profit-margin",
            "revenue-calculator", "roas-calculator",
            "bill-generator", "credit-note", "expense-report", "invoice-generator", "invoice-hours",
            "packing-slip", "proforma-invoice", "purchase-order", "quote-generator", "receipt-generator",
            "social-character-counter",
        ]
        XCTAssertEqual(Set(engines.keys), expected)
        XCTAssertEqual(engines.count, 25)
    }

    // MARK: Caption family

    func testCaptionBoundaries280() async throws {
        let at280 = String(repeating: "a", count: 280)
        let out = try await run("caption-formatter", text: at280, options: ["platform": .string("twitter")])
        XCTAssertEqual(out.text?.contains("Characters: 280"), true)
        XCTAssertEqual(out.text?.contains("Remaining: 0"), true)
        XCTAssertEqual(out.text?.contains("Limit: 280"), true)

        let at281 = at280 + "a"
        let over = try await run("caption-formatter", text: at281, options: ["platform": .string("twitter")])
        XCTAssertEqual(over.text?.contains("Characters: 281"), true)
        XCTAssertEqual(over.text?.contains("Remaining: -1"), true)
    }

    func testCaptionPlatformLimitsAndTags() async throws {
        let out = try await run("caption-formatter", text: "Hello @team see #Swift and #Swift #Apps",
                                options: ["platform": .string("instagram")])
        XCTAssertEqual(out.text?.contains("Limit: 2200"), true)
        XCTAssertEqual(out.text?.contains("Hashtags: #Swift, #Apps"), true)
        XCTAssertEqual(out.text?.contains("Mentions: @team"), true)
    }

    func testHashtagFormatterFromWords() async throws {
        let out = try await run("hashtag-formatter", text: "", options: ["words": .string("hello world, swift code")])
        XCTAssertEqual(out.text?.contains("Count: 2"), true)
        XCTAssertEqual(out.text?.contains("Formatted: #helloWorld #swiftCode"), true)
    }

    func testLineBreakFormatter() async throws {
        let out = try await run("line-break-formatter", text: "one two three four five six seven",
                                options: ["width": .number(10)])
        XCTAssertEqual(out.text?.contains("Formatted: one two\nthree four\nfive six\nseven"), true)
    }

    func testThreadSplitter() async throws {
        let text = Array(repeating: "word", count: 120).joined(separator: " ")
        let out = try await run("thread-splitter", text: text, options: ["limit": .number(280)])
        let body = try XCTUnwrap(out.text)
        XCTAssertEqual(body.contains("(1/"), true)
        XCTAssertEqual(body.contains("---"), true)
        if case .number(let parts)? = out.metadata["parts"] {
            XCTAssertGreaterThanOrEqual(parts, 2)
        } else { XCTFail("parts metadata missing") }
    }

    func testSocialCharacterCounter() async throws {
        let out = try await run("social-character-counter", text: String(repeating: "a", count: 281))
        XCTAssertEqual(out.text, "281 / 280 characters (1 over)")
        let ok = try await run("social-character-counter", text: "hello", options: ["platform": .string("instagram")])
        XCTAssertEqual(ok.text, "5 / 2200 characters (2195 left)")
        await XCTAssertThrowsInvalid(slug: "social-character-counter") { try await self.run("social-character-counter", text: nil) }
    }

    // MARK: Compound calculators (hand-verified)

    func testBreakEven() async throws {
        let out = try await run("break-even-calculator", options: [
            "fixedCosts": .number(10000), "price": .number(50), "variableCost": .number(30)])
        XCTAssertEqual(out.text?.contains("Contribution: 20"), true)
        XCTAssertEqual(out.text?.contains("Break Even Units: 500"), true)
        XCTAssertEqual(out.text?.contains("Break Even Revenue: 25000"), true)
    }

    func testBreakEvenInvalidThrows() async {
        do {
            _ = try await run("break-even-calculator", options: ["fixedCosts": .number(100), "price": .number(20), "variableCost": .number(30)])
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e, .invalidInput(slug: "break-even-calculator", message: "Price must exceed variable cost."))
        } catch { XCTFail("wrong error: \(error)") }
    }

    func testCommission() async throws {
        let out = try await run("commission-calculator", options: [
            "sales": .number(100000), "rate": .number(5), "tierRate": .number(10), "threshold": .number(50000)])
        XCTAssertEqual(out.text?.contains("Base Commission: 5000"), true)
        XCTAssertEqual(out.text?.contains("Bonus: 5000"), true)
        XCTAssertEqual(out.text?.contains("Total Commission: 10000"), true)
        XCTAssertEqual(out.text?.contains("Effective Rate: 10"), true)
    }

    func testConversionRate() async throws {
        let out = try await run("conversion-rate", options: ["conversions": .number(50), "visitors": .number(1000)])
        XCTAssertEqual(out.text?.contains("Conversion Rate: 5"), true)
        XCTAssertEqual(out.text?.contains("Visitors Per Conversion: 20"), true)
    }

    func testCpcCpmCtr() async throws {
        let cpc = try await run("cpc-calculator", options: ["cost": .number(500), "clicks": .number(250)])
        XCTAssertEqual(cpc.text?.contains("Cpc: 2"), true)
        XCTAssertEqual(cpc.text?.contains("Clicks Per Dollar: 0.5"), true)
        let cpm = try await run("cpm-calculator", options: ["cost": .number(500), "impressions": .number(100000)])
        XCTAssertEqual(cpm.text?.contains("Cpm: 5"), true)
        XCTAssertEqual(cpm.text?.contains("Cost Per Impression: 0.005"), true)
        let ctr = try await run("ctr-calculator", options: ["clicks": .number(250), "impressions": .number(10000)])
        XCTAssertEqual(ctr.text?.contains("Ctr: 2.5"), true)
        XCTAssertEqual(ctr.text?.contains("Impressions Per Click: 40"), true)
    }

    func testMarkupAndProfitMargin() async throws {
        let markup = try await run("markup-calculator", options: ["cost": .number(100), "markup": .number(25)])
        XCTAssertEqual(markup.text?.contains("Selling Price: 125"), true)
        XCTAssertEqual(markup.text?.contains("Gross Profit: 25"), true)
        XCTAssertEqual(markup.text?.contains("Margin Percent: 20"), true)
        let profit = try await run("profit-margin", options: ["cost": .number(60), "price": .number(100)])
        XCTAssertEqual(profit.text?.contains("Profit: 40"), true)
        XCTAssertEqual(profit.text?.contains("Margin Percent: 40"), true)
        XCTAssertEqual(profit.text?.contains("Markup Percent: 66.6667"), true)
    }

    func testRevenueCalculator() async throws {
        let out = try await run("revenue-calculator", options: [
            "customers": .number(1000), "arpu": .number(25), "growth": .number(5), "months": .number(12)])
        XCTAssertEqual(out.text?.contains("Revenue Now: 25000"), true)
        XCTAssertEqual(out.text?.contains("Monthly: 26250"), true)
    }

    func testRoas() async throws {
        let out = try await run("roas-calculator", options: ["revenue": .number(5000), "spend": .number(1000)])
        XCTAssertEqual(out.text?.contains("Roas: 5"), true)
        XCTAssertEqual(out.text?.contains("Roas Percent: 500"), true)
        XCTAssertEqual(out.text?.contains("Profit: 4000"), true)
        XCTAssertEqual(out.text?.contains("Break Even Roas: 1"), true)
    }

    // MARK: Invoice PDFs

    private func pdfText(_ data: Data) -> String {
        guard let doc = PDFDocument(data: data) else { return "" }
        var out = ""
        for i in 0..<doc.pageCount { out += "\n" + (doc.page(at: i)?.string ?? "") }
        return out
    }
    private func pdfText(_ out: ToolOutput) throws -> String {
        let file = try XCTUnwrap(out.files.first)
        return pdfText(file.data)
    }

    func testInvoiceTotalsHandVerified() async throws {
        // items: 2*100 + 1*50 = 250; discount 10% = 25; item tax 10% of 200 = 20;
        // doc tax 5% of 225 = 11.25; tax total 31.25; total 250-25+31.25 = 256.25
        let out = try await run("invoice-generator", options: [
            "items": .string("Widget | 2 | 100 | 10\nService | 1 | 50 | 0"),
            "taxRate": .number(5), "discount": .number(10), "currency": .string("USD"),
        ])
        XCTAssertEqual(out.preview?.kind, .pdf)
        XCTAssertEqual(out.files.count, 1)
        XCTAssertEqual(out.files.first?.name, "invoice-generator.pdf")
        XCTAssertEqual(out.text?.contains("Total: USD 256.25"), true)
        let text = try pdfText(out)
        XCTAssertEqual(text.contains("INVOICE"), true)
        XCTAssertEqual(text.contains("USD 256.25"), true)
        XCTAssertEqual(text.contains("USD 250.00"), true)
        guard let data = out.files.first?.data else { XCTFail("no data"); return }
        XCTAssertEqual(Array(data.prefix(4)), Array("%PDF".utf8))
        let doc = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 1)
    }

    func testInvoiceHoursDoubleTaxParity() async throws {
        // Web parity: item taxPercent = taxRate (10% of 750 = 75) PLUS doc tax 10% of 750 = 75.
        let out = try await run("invoice-hours", options: [
            "hours": .number(10), "rate": .number(75), "taxRate": .number(10), "currency": .string("USD")])
        XCTAssertEqual(out.text?.contains("Total: USD 900.00"), true)
        let text = try pdfText(out)
        XCTAssertEqual(text.contains("USD 900.00"), true)
    }

    func testAllInvoiceSlugsProducePDFs() async throws {
        let titles: [String: String] = [
            "bill-generator": "BILL", "credit-note": "CREDIT NOTE", "expense-report": "EXPENSE REPORT",
            "invoice-generator": "INVOICE", "packing-slip": "PACKING SLIP", "proforma-invoice": "PROFORMA INVOICE",
            "purchase-order": "PURCHASE ORDER", "quote-generator": "QUOTE / ESTIMATE", "receipt-generator": "RECEIPT",
        ]
        for (slug, title) in titles {
            let out = try await run(slug, options: ["items": .string("Consulting services | 1 | 500 | 0")])
            XCTAssertEqual(out.preview?.kind, .pdf, slug)
            XCTAssertEqual(out.files.first?.name, "\(slug).pdf", slug)
            XCTAssertGreaterThanOrEqual(out.files.first?.data.count ?? 0, 8, slug)
            let doc = try XCTUnwrap(PDFDocument(data: out.files.first?.data ?? Data()), slug)
            XCTAssertGreaterThanOrEqual(doc.pageCount, 1, slug)
            let text = try pdfText(out)
            XCTAssertEqual(text.contains(title), true, slug + ": " + text.prefix(200).description)
            if slug == "invoice-generator" { XCTAssertEqual(text.contains("USD 500.00"), true) }
        }
        let hours = try await run("invoice-hours", options: ["hours": .number(2), "rate": .number(100)])
        XCTAssertEqual(try pdfText(hours).contains("USD 200.00"), true)
    }

    func testPDFLongNamesDoNotCrash() async throws {
        let longName = String(repeating: "VeryLongBusinessNameWithoutSpaces", count: 12)
        let out = try await run("invoice-generator", options: [
            "from": .string(longName), "to": .string(String(repeating: "Customer ", count: 40)),
            "items": .string("\(longName) | 1 | 10 | 0")])
        let doc = try XCTUnwrap(PDFDocument(data: out.files.first?.data ?? Data()))
        XCTAssertGreaterThanOrEqual(doc.pageCount, 1)
    }

    func testPDFKindOptionDispatch() async throws {
        // Web alias dispatch: invoice-generator engine with kind=receipt-generator -> Receipt PDF.
        let out = try await run("invoice-generator", options: [
            "kind": .string("receipt-generator"), "items": .string("Item | 1 | 10 | 0")])
        XCTAssertEqual(out.files.first?.name, "receipt-generator.pdf")
        XCTAssertEqual(try pdfText(out).contains("RECEIPT"), true)
    }
}

private extension XCTestCase {
    func XCTAssertThrowsInvalid(slug: String, _ block: () async throws -> ToolOutput) async {
        do {
            _ = try await block()
            XCTFail("expected invalidInput for \(slug)")
        } catch let e as EngineError {
            guard case .invalidInput = e else { XCTFail("expected invalidInput, got \(e)"); return }
        } catch { XCTFail("wrong error: \(error)") }
    }
}
