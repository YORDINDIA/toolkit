import Foundation
import XCTest
@testable import ToolKitCore

final class DataPkgTests: XCTestCase {
    private var engines: [String: any ToolEngine] { DataPackage.engines() }

    private func run(_ slug: String, text: String? = nil, options: [String: OptionValue] = [:]) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug])
        return try await engine.run(ToolInput(slug: slug, text: text, options: OptionBag(values: options)))
    }

    private func capCSV() -> String { "name,age,city\nAna,30,Paris\nBob,25,London\nAna,30,Paris" }

    func testEngineCount38() {
        XCTAssertEqual(engines.count, 38)
        let expected = [
            "csv-analyzer", "csv-chart", "csv-cleaner", "csv-delimiter-converter", "csv-duplicates",
            "csv-formatter", "csv-merge-columns", "csv-missing", "csv-sort-filter", "csv-split-column",
            "csv-studio", "csv-to-json", "csv-to-sql", "csv-to-tsv", "csv-validator", "json-diff",
            "json-escape", "json-flatten", "json-formatter", "json-minifier", "json-path", "json-schema",
            "json-sort-keys", "json-studio", "json-to-csv", "json-to-sql", "json-to-typescript",
            "json-unescape", "json-unflatten", "json-validator", "json-viewer", "mock-csv",
            "mock-data-generator", "percentile-calculator", "standard-deviation",
            "statistics-calculator", "tsv-to-csv", "yaml-json",
        ]
        XCTAssertEqual(Set(engines.keys), Set(expected))
    }

    // MARK: CSV happy paths

    func testCSVStudio() async throws {
        let out = try await run("csv-studio", text: capCSV())
        XCTAssertEqual(out.text, capCSV())
        XCTAssertEqual(out.metadata["rows"], .number(3))
    }

    func testCSVAnalyzer() async throws {
        let out = try await run("csv-analyzer", text: capCSV())
        XCTAssertEqual(out.text, "name: string, missing 0, distinct 2\nage: number, missing 0, distinct 2\ncity: string, missing 0, distinct 2")
    }

    func testCSVCleaner() async throws {
        let out = try await run("csv-cleaner", text: capCSV())
        XCTAssertEqual(out.text, "name,age,city\nAna,30,Paris\nBob,25,London")
    }

    func testCSVChart() async throws {
        let out = try await run("csv-chart", text: "month,rev\nJan,10\nFeb,20", options: ["chart": .string("bar"), "x": .string("month"), "y": .string("rev")])
        XCTAssertTrue(out.text?.contains("<svg") ?? false)
        XCTAssertTrue(out.text?.contains("rev by month") ?? false)
        XCTAssertEqual(out.preview?.kind, .chart)
        guard case .string(let data) = out.metadata["data"] else { XCTFail("metadata data"); return }
        XCTAssertTrue(data.contains("Jan"))
    }

    func testCSVDelimiterConverter() async throws {
        let out = try await run("csv-delimiter-converter", text: "a,b\n1,2", options: ["from": .string(","), "to": .string(";")])
        XCTAssertEqual(out.text, "a;b\n1;2")
    }

    func testCSVDuplicates() async throws {
        let out = try await run("csv-duplicates", text: capCSV())
        XCTAssertEqual(out.text, "Rows 1, 3: Ana | 30 | Paris")
        let removed = try await run("csv-duplicates", text: capCSV(), options: ["remove": .bool(true)])
        XCTAssertEqual(removed.text, "name,age,city\nAna,30,Paris\nBob,25,London")
    }

    func testCSVFormatter() async throws {
        let out = try await run("csv-formatter", text: "a, b\n 1 , 2 ")
        XCTAssertEqual(out.text, "a,b\n1,2")
        let quoted = try await run("csv-formatter", text: "a,b\n1,2", options: ["quoteAll": .bool(true)])
        XCTAssertEqual(quoted.text, "\"a\",\"b\"\n\"1\",\"2\"")
    }

    func testCSVMergeColumns() async throws {
        let out = try await run("csv-merge-columns", text: capCSV(), options: ["columns": .string("name,city"), "target": .string("label"), "separator": .string(" ")])
        XCTAssertEqual(out.text, "age,label\n30,Ana Paris\n25,Bob London\n30,Ana Paris")
    }

    func testCSVMissing() async throws {
        let out = try await run("csv-missing", text: "a,b\n1,\n2,3\n,4")
        XCTAssertEqual(out.text, "a: 1 missing (33.3%)\nb: 1 missing (33.3%)")
    }

    func testCSVSortFilter() async throws {
        let sorted = try await run("csv-sort-filter", text: capCSV(), options: ["sortBy": .string("age"), "descending": .bool(true)])
        XCTAssertEqual(sorted.text, "name,age,city\nAna,30,Paris\nAna,30,Paris\nBob,25,London")
        let filtered = try await run("csv-sort-filter", text: capCSV(), options: ["query": .string("paris")])
        XCTAssertEqual(filtered.text, "name,age,city\nAna,30,Paris\nAna,30,Paris")
    }

    func testCSVSplitColumn() async throws {
        let out = try await run("csv-split-column", text: "pair,n\na-b,1", options: ["column": .string("pair"), "splitBy": .string("-")])
        XCTAssertEqual(out.text, "pair,pair_1,pair_2,n\na-b,a,b,1")
    }

    func testCSVToJSON() async throws {
        let out = try await run("csv-to-json", text: "a,b\n1,2")
        XCTAssertEqual(out.text, "[\n  {\n    \"a\": \"1\",\n    \"b\": \"2\"\n  }\n]")
    }

    func testCSVToSQL() async throws {
        let out = try await run("csv-to-sql", text: "name,age\nAna,30", options: ["table": .string("people")])
        XCTAssertEqual(out.text, "INSERT INTO \"people\" (\"name\", \"age\") VALUES ('Ana', '30');")
        let withCreate = try await run("csv-to-sql", text: "name\nAna", options: ["createTable": .bool(true)])
        XCTAssertTrue(withCreate.text?.contains("CREATE TABLE \"data\"") ?? false)
    }

    func testCSVToTSV() async throws {
        let out = try await run("csv-to-tsv", text: "a,b\n1,2")
        XCTAssertEqual(out.text, "a\tb\n1\t2")
    }

    func testCSVValidator() async throws {
        let valid = try await run("csv-validator", text: "a,b\n1,2")
        XCTAssertEqual(valid.text, "CSV is valid.")
        let dup = try await run("csv-validator", text: "a,a\n1,2")
        XCTAssertTrue(dup.text?.contains("Duplicate header \"a\" (2 times).") ?? false)
    }

    func testTSVToCSV() async throws {
        let out = try await run("tsv-to-csv", text: "a\tb\n1\t2")
        XCTAssertEqual(out.text, "a,b\n1,2")
    }

    func testCSVQuotedBOMCRLF() async throws {
        let bom = try await run("csv-to-json", text: "\u{FEFF}a,b\r\n1,2\r\n")
        XCTAssertTrue(bom.text?.contains("\"a\": \"1\"") ?? false)
        let quoted = try await run("csv-to-json", text: "a,b\n\"x,y\",\"q\"\"z\"\n\"line1\nline2\",2")
        XCTAssertTrue(quoted.text?.contains("\"x,y\"") ?? false)
        XCTAssertTrue(quoted.text?.contains("q\\\"z") ?? false)
        XCTAssertTrue(quoted.text?.contains("line1\\nline2") ?? false)
    }

    func testCSVRaggedRows() async throws {
        let out = try await run("csv-validator", text: "a,b,c\n1,2\n")
        XCTAssertTrue(out.text?.contains("Row 0: Too few fields: expected 3 fields but parsed 2") ?? false)
    }

    func testCSVDelimiterDetectAndNoHeader() async throws {
        let detected = try await run("csv-to-json", text: "a;b\n1;2", options: ["delimiter": .string("auto")])
        XCTAssertTrue(detected.text?.contains("\"a\": \"1\"") ?? false)
        let noHeader = try await run("csv-to-json", text: "1,2\n3,4", options: ["hasHeader": .bool(false)])
        XCTAssertTrue(noHeader.text?.contains("\"Column 1\": \"1\"") ?? false)
        XCTAssertTrue(noHeader.text?.contains("\"Column 2\": \"4\"") ?? false)
    }

    func testCSVEmptyThrows() async throws {
        do {
            _ = try await run("csv-to-json", text: "   ")
            XCTFail("expected throw")
        } catch let EngineError.invalidInput(_, message) {
            XCTAssertEqual(message, "CSV input is empty.")
        }
    }

    // MARK: JSON happy paths

    func testJSONStudioAndFormatter() async throws {
        let studio = try await run("json-studio", text: "{\"b\":1,\"a\":2}")
        XCTAssertEqual(studio.text, "{\n  \"b\": 1,\n  \"a\": 2\n}")
        let formatted = try await run("json-formatter", text: "{\"b\":1}", options: ["indent": .number(4)])
        XCTAssertEqual(formatted.text, "{\n    \"b\": 1\n}")
        let tabbed = try await run("json-formatter", text: "{\"b\":1}", options: ["indent": .string("tab")])
        XCTAssertEqual(tabbed.text, "{\n\t\"b\": 1\n}")
    }

    func testJSONNumberSemantics() async throws {
        let out = try await run("json-formatter", text: "{\"a\":-0,\"b\":12345678901234567890}")
        // matches JS Number()/JSON.stringify: -0 -> 0, big int rounds via Double
        XCTAssertEqual(out.text, "{\n  \"a\": 0,\n  \"b\": 12345678901234567000\n}")
    }

    func testJSONMalformedPositions() async throws {
        do {
            _ = try await run("json-formatter", text: "{\n  \"a\": }")
            XCTFail("expected throw")
        } catch let EngineError.invalidInput(_, message) {
            XCTAssertTrue(message.contains("line 2, column 8"), message)
            XCTAssertTrue(message.contains("Unexpected token '}'"), message)
        }
        do {
            _ = try await run("json-formatter", text: "{} x")
            XCTFail("expected throw")
        } catch let EngineError.invalidInput(_, message) {
            XCTAssertTrue(message.contains("Unexpected trailing character 'x'"), message)
            XCTAssertTrue(message.contains("line 1, column 4"), message)
        }
        do {
            _ = try await run("json-formatter", text: "")
            XCTFail("expected throw")
        } catch let EngineError.invalidInput(_, message) {
            XCTAssertTrue(message.contains("line 1, column 1"), message)
            XCTAssertTrue(message.contains("JSON input is empty."), message)
        }
    }

    func testJSONValidator() async throws {
        let valid = try await run("json-validator", text: "{\"a\":1}")
        XCTAssertEqual(valid.text, "Valid JSON.")
        let invalid = try await run("json-validator", text: "{\n  \"a\": }")
        XCTAssertTrue(invalid.text?.contains("Invalid JSON at line 2, column 8") ?? false)
        XCTAssertEqual(invalid.metadata["valid"], .number(0))
    }

    func testJSONViewer() async throws {
        let out = try await run("json-viewer", text: "{\"a\":[1]}")
        XCTAssertEqual(out.text, "{\n  \"a\": [\n    1\n  ]\n}")
        XCTAssertEqual(out.preview?.kind, .html)
        XCTAssertTrue(out.preview?.text?.contains("dsh-json-tree") ?? false)
    }

    func testJSONSchema() async throws {
        let out = try await run("json-schema", text: "{\"name\":\"x\",\"tags\":[\"a\"]}")
        XCTAssertTrue(out.text?.contains("\"type\": \"string\"") ?? false)
        XCTAssertTrue(out.text?.contains("\"type\": \"array\"") ?? false)
        XCTAssertTrue(out.text?.contains("\"required\": [") ?? false)
    }

    func testJSONDiff() async throws {
        let out = try await run("json-diff", text: "{\"b\":1,\"a\":{\"y\":[1,2],\"x\":true}}",
                                options: ["second": .string("{\"b\":2,\"a\":{\"y\":[1,3]}}")])
        XCTAssertTrue(out.text?.contains("CHANGED $.b: 1 -> 2") ?? false, out.text ?? "")
        XCTAssertTrue(out.text?.contains("CHANGED $.a.y[1]: 2 -> 3") ?? false)
        XCTAssertTrue(out.text?.contains("REMOVED $.a.x: true") ?? false)
        let same = try await run("json-diff", text: "{\"a\":1}", options: ["second": .string("{\"a\":1}")])
        XCTAssertEqual(same.text, "Documents are identical.")
    }

    func testJSONMinifier() async throws {
        let out = try await run("json-minifier", text: "{\n  \"a\": 1\n}")
        XCTAssertEqual(out.text, "{\"a\":1}")
        XCTAssertEqual(out.metadata["savedBytes"], .number(5))
    }

    func testJSONSortKeys() async throws {
        let out = try await run("json-sort-keys", text: "{\"b\":1,\"a\":{\"d\":4,\"c\":3}}")
        XCTAssertEqual(out.text, "{\n  \"a\": {\n    \"c\": 3,\n    \"d\": 4\n  },\n  \"b\": 1\n}")
    }

    func testJSONFlattenUnflattenRoundTrip() async throws {
        let flat = try await run("json-flatten", text: "{\"b\":1,\"a\":{\"y\":[1,2],\"x\":true}}")
        XCTAssertEqual(flat.text, "{\n  \"b\": 1,\n  \"a.y\": [\n    1,\n    2\n  ],\n  \"a.x\": true\n}")
        let back = try await run("json-unflatten", text: flat.text)
        XCTAssertEqual(back.text, "{\n  \"b\": 1,\n  \"a\": {\n    \"y\": [\n      1,\n      2\n    ],\n    \"x\": true\n  }\n}")
    }

    func testJSONEscapeUnescape() async throws {
        let esc = try await run("json-escape", text: "he\"llo\n")
        XCTAssertEqual(esc.text, "\"he\\\"llo\\n\"")
        let unesc = try await run("json-unescape", text: "\"a\\tb\"")
        XCTAssertEqual(unesc.text, "a\tb")
        do {
            _ = try await run("json-unescape", text: "123")
            XCTFail("expected throw")
        } catch let EngineError.invalidInput(_, message) {
            XCTAssertTrue(message.contains("not a string"), message)
        }
    }

    func testJSONPath() async throws {
        let out = try await run("json-path", text: "{\"a\":{\"y\":[1,3]}}", options: ["path": .string("$.a.y[1]")])
        XCTAssertEqual(out.text, "[\n  3\n]")
        let all = try await run("json-path", text: "{\"a\":{\"x\":1},\"b\":{\"x\":2}}", options: ["path": .string("$..x")])
        XCTAssertEqual(all.metadata["matches"], .number(2))
    }

    func testJSONToTypeScript() async throws {
        let out = try await run("json-to-typescript", text: "{\"name\":\"x\",\"age\":3}", options: ["rootName": .string("User")])
        XCTAssertEqual(out.text, "export interface User {\n  name: string;\n  age: number;\n}\n")
    }

    func testJSONToCSVAndSQL() async throws {
        let sample = "[{\"a\":1,\"b\":\"x\"},{\"a\":2,\"b\":\"y\",\"c\":true}]"
        let csv = try await run("json-to-csv", text: sample)
        XCTAssertEqual(csv.text, "a,b,c\n1,x,\n2,y,true")
        let sql = try await run("json-to-sql", text: sample, options: ["table": .string("t")])
        XCTAssertTrue(sql.text?.contains("INSERT INTO \"t\" (\"a\", \"b\", \"c\") VALUES ('1', 'x', NULL);") ?? false, sql.text ?? "")
        XCTAssertTrue(sql.text?.contains("VALUES ('2', 'y', 'true');") ?? false)
    }

    func testCSVJSONRoundTrip() async throws {
        let json = try await run("csv-to-json", text: "a,b\n1,2")
        let back = try await run("json-to-csv", text: json.text)
        XCTAssertEqual(back.text, "a,b\n1,2")
    }

    func testYAMLJSON() async throws {
        let toJSON = try await run("yaml-json", text: "a: 1\nb:\n  - x\n  - y\nc: true\n")
        XCTAssertEqual(toJSON.text, "{\n  \"a\": 1,\n  \"b\": [\n    \"x\",\n    \"y\"\n  ],\n  \"c\": true\n}")
        let toYAML = try await run("yaml-json", text: "{\"a\":1,\"b\":[1,2]}")
        XCTAssertEqual(toYAML.text, "a: 1\nb:\n  - 1\n  - 2\n")
        let nested = try await run("yaml-json", text: "[{\"a\":1},{\"a\":2}]", options: ["direction": .string("json-to-yaml")])
        XCTAssertEqual(nested.text, "- a: 1\n- a: 2\n")
    }

    // MARK: Statistics

    func testStatisticsCalculator() async throws {
        let out = try await run("statistics-calculator", text: "1,2,3,4")
        let expected = [
            "count: 4", "mean: 2.5", "median: 2.5", "min: 1", "max: 4", "range: 3",
            "variancePopulation: 1.25", "varianceSample: 1.6667",
            "stdDevPopulation: 1.118", "stdDevSample: 1.291",
            "q1: 1.75", "q2: 2.5", "q3: 3.25", "iqr: 1.5",
        ].joined(separator: "\n")
        XCTAssertEqual(out.text, expected)
    }

    func testStandardDeviation() async throws {
        let out = try await run("standard-deviation", text: "1,2,3,4,5")
        XCTAssertEqual(out.text, "Sample standard deviation: 1.5811388300841898\nPopulation standard deviation: 1.4142135623730951\nSample variance: 2.5\nPopulation variance: 2")
    }

    func testPercentileCalculator() async throws {
        let out = try await run("percentile-calculator", text: "1,2,3,4")
        XCTAssertTrue(out.text?.contains("Q1: 1.75") ?? false)
        XCTAssertTrue(out.text?.contains("Q3: 3.25") ?? false)
        XCTAssertTrue(out.text?.contains("IQR: 1.5") ?? false)
        XCTAssertTrue(out.text?.contains("P50: 2.5") ?? false)
        XCTAssertTrue(out.text?.contains("P90: 3.7") ?? false)
    }

    // MARK: Mock

    func testMockDataGeneratorSeeded() async throws {
        let out = try await run("mock-data-generator", options: ["count": .number(2), "seed": .number(42)])
        XCTAssertTrue(out.text?.contains("\"id\": 1") ?? false)
        XCTAssertTrue(out.text?.contains("\"id\": 2") ?? false)
        XCTAssertTrue(out.text?.contains("\"name\": \"Blair\"") ?? false)
        XCTAssertTrue(out.text?.contains("\"age\": 23") ?? false)
        XCTAssertEqual(out.metadata["records"], .number(2))
        // same seed reproduces exactly
        let again = try await run("mock-data-generator", options: ["count": .number(2), "seed": .number(42)])
        XCTAssertEqual(out.text, again.text)
    }

    func testMockDataGeneratorShapeWithoutSeed() async throws {
        let out = try await run("mock-data-generator", options: ["count": .number(3)])
        let lines = (out.text ?? "").components(separatedBy: "\n")
        XCTAssertTrue(lines.contains { $0.contains("\"email\": \"user1@example.com\"") })
        XCTAssertTrue(lines.contains { $0.contains("\"email\": \"user3@example.com\"") })
        XCTAssertEqual(out.metadata["records"], .number(3))
        let csvOut = try await run("mock-data-generator", options: ["count": .number(2), "format": .string("csv")])
        XCTAssertTrue(csvOut.text?.hasPrefix("id,name,email,age,city,active") ?? false)
    }

    func testMockCSV() async throws {
        let out = try await run("mock-csv", options: ["columns": .string("id,name,age"), "count": .number(3), "seed": .number(42)])
        let lines = (out.text ?? "").components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines.first, "id,name,age")
        XCTAssertTrue(lines[1].hasPrefix("1,"))
        XCTAssertEqual(out.metadata["columns"], .number(3))
    }
}
