import Foundation
import XCTest
@testable import ToolKitCore

private struct TextVector: Decodable { let id: String, input: String, expected: String }
private struct WebTextContract: Decodable {
    struct Row: Decodable {
        struct Options: Decodable { let mode: String?, dataUrl: Bool? }
        let id: String, input: String, outcome: String
        let options: Options
        let expected: String?
        // A numeric representation keeps a leading-BOM expectation independent of
        // platform string decoding behavior.
        let expectedUTF8: [UInt8]?
    }
    let cases: [Row]
}

final class LocalToolTests: XCTestCase {
    func testSharedWebContract() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("contracts/text-tools.v1.json")
        let contract = try JSONDecoder().decode(WebTextContract.self, from: Data(contentsOf: url))
        var covered = Set<LocalTool>()
        for row in contract.cases {
            let tool = try XCTUnwrap(LocalTool(rawValue: row.id), row.id)
            covered.insert(tool)
            let run = { try tool.run(row.input, decode: row.options.mode == "decode",
                                     dataURL: row.options.dataUrl == true, fullURI: row.options.mode == "uri") }
            if row.outcome == "error" {
                XCTAssertThrowsError(try run(), row.id)
            } else {
                let expectedBytes = try row.expectedUTF8 ?? Array(XCTUnwrap(row.expected, row.id).utf8)
                XCTAssertEqual(Array(try run().utf8), expectedBytes, row.id + ": " + row.input.debugDescription)
            }
        }
        let newURL = try XCTUnwrap(Bundle.module.url(forResource: "text-counters.v1", withExtension: "json", subdirectory: "Fixtures"))
        let newRows = try JSONDecoder().decode([TextVector].self, from: Data(contentsOf: newURL))
        for row in newRows {
            let tool = try XCTUnwrap(LocalTool(rawValue: row.id))
            covered.insert(tool)
            // UTF-8 bytes, not canonical Swift String equality, are the contract.
            XCTAssertEqual(Array(try tool.run(row.input).utf8), Array(row.expected.utf8), row.id + ": " + row.input.debugDescription)
        }
        XCTAssertEqual(covered, Set(LocalTool.allCases))
    }

    func testLimitsAndMalformedInput() throws {
        XCTAssertEqual(try LocalTool.htmlEntities.run(""), "")
        XCTAssertEqual(try LocalTool.base64Decode.run("T\u{feff}WE="), "Ma")
        XCTAssertThrowsError(try LocalTool.base64Decode.run("T\u{85}WE="))
        XCTAssertThrowsError(try LocalTool.base64.run(String(repeating: "é", count: LocalTool.limit / 2 + 1)))
        XCTAssertThrowsError(try LocalTool.urlDecode.run("%ED%A0%80"))
        XCTAssertThrowsError(try LocalTool.base64Decode.run("QQ=A"))
        XCTAssertEqual(try LocalTool.base64.run("QQ==", decode: true), "A")
        XCTAssertEqual(try LocalTool.base64Decode.run("77u/QQ=="), "A")
        XCTAssertEqual(try LocalTool.base64Decode.run("/w=="), "�")
    }

    func testTextCounterLimits() throws {
        let value = String(repeating: "a", count: LocalTool.limit)
        let expected = [LocalTool.wordCounter: "Words: 1\nUnique words: 1",
                        .characterCounter: "Characters: 262144\nWithout spaces: 262144\nBytes: 262144",
                        .lineCounter: "Lines: 1\nNon-blank: 1\nBlank: 0\nLongest line: 262144 characters (line 1)",
                        .removeEmptyLines: value]
        for (tool, answer) in expected {
            XCTAssertEqual(try tool.run(value), answer)
            XCTAssertThrowsError(try tool.run(value + "x"))
        }
    }

    func testRoundTrips() throws {
        for value in ["a\u{0}b", ";,/?:@&=+$#", "e\u{301} 🌍", "العربية 123", "100%", "\r\n"] {
            XCTAssertEqual(try LocalTool.urlDecode.run(LocalTool.urlEncode.run(value)), value)
            XCTAssertEqual(try LocalTool.base64Decode.run(LocalTool.base64.run(value)), value)
        }
        XCTAssertEqual(try LocalTool.urlDecode.run("%2f%2F%23%3f", fullURI: true), "%2f%2F%23%3f")
    }
}
