import Foundation
import XCTest
@testable import ToolKitCore

final class LocalToolTests: XCTestCase {
    func testSharedWebContract() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("contracts/text-tools.v1.json")
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let rows = try XCTUnwrap(object["cases"] as? [[String: Any]])
        var covered = Set<LocalTool>()
        for row in rows {
            guard let id = row["id"] as? String, let tool = LocalTool(rawValue: id) else { continue }
            covered.insert(tool)
            let source = try XCTUnwrap(row["input"] as? String), opts = try XCTUnwrap(row["options"] as? [String: Any])
            let run = { try tool.run(source, decode: opts["mode"] as? String == "decode",
                                     dataURL: opts["dataUrl"] as? Bool == true, fullURI: opts["mode"] as? String == "uri") }
            if row["outcome"] as? String == "error" { XCTAssertThrowsError(try run(), id) }
            else { XCTAssertEqual(try run(), row["expected"] as? String, id) }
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

    func testRoundTrips() throws {
        for value in ["a\u{0}b", ";,/?:@&=+$#", "e\u{301} 🌍", "العربية 123", "100%", "\r\n"] {
            XCTAssertEqual(try LocalTool.urlDecode.run(LocalTool.urlEncode.run(value)), value)
            XCTAssertEqual(try LocalTool.base64Decode.run(LocalTool.base64.run(value)), value)
        }
        XCTAssertEqual(try LocalTool.urlDecode.run("%2f%2F%23%3f", fullURI: true), "%2f%2F%23%3f")
    }
}
