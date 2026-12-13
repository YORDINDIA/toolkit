import Foundation
import XCTest
@testable import ToolKitCore

final class CatalogTests: XCTestCase {
    func testCatalogLoads546() throws {
        let catalog = try CatalogLoader.load()
        XCTAssertEqual(catalog.tools.count, 546)
        XCTAssertEqual(Set(catalog.tools.map(\.id)).count, 546)
        XCTAssertEqual(catalog.categories.count, 13)
        XCTAssertEqual(Set(catalog.tools.map(\.impl)).count, 117)
    }

    func testLegacyEnginesRunThroughRegistry() async throws {
        let catalog = try CatalogLoader.load()
        func spec(_ id: String) throws -> ToolSpec {
            try XCTUnwrap(catalog.tools.first { $0.id == id })
        }
        let encoded = try await EngineRegistry.run(spec: spec("base64"), text: "ToolKit")
        XCTAssertEqual(encoded.text, "VG9vbEtpdA==")
        let decoded = try await EngineRegistry.run(spec: spec("base64-decode"), text: "VG9vbEtpdA==")
        XCTAssertEqual(decoded.text, "ToolKit")
        let counted = try await EngineRegistry.run(spec: spec("word-counter"), text: "one two two")
        XCTAssertEqual(counted.text, "Words: 3\nUnique words: 2")
        // Every catalog slug has exactly one registered engine.
        let catalogIDs = Set(catalog.tools.map(\.id))
        XCTAssertEqual(Set(EngineRegistry.enginesBySlug.keys), catalogIDs)
        // Codec-limited routes carry an explicit reason and report unsupported.
        for slug in ["pdf-to-webp", "jpg-to-webp", "png-to-webp"] {
            XCTAssertNotNil(EngineRegistry.unsupportedReason(for: slug), slug)
            XCTAssertFalse(EngineRegistry.isSupported(slug: slug), slug)
        }
        XCTAssertTrue(EngineRegistry.isSupported(slug: "base64"))
        // Implemented slug with missing required file must throw a typed
        // error, never empty success (photo-editor: malformed, not unsupported).
        do {
            _ = try await EngineRegistry.run(spec: spec("photo-editor"))
            XCTFail("expected invalid-input error")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
    }

    func testOptionBagMergesPresetOverDefault() throws {
        let catalog = try CatalogLoader.load()
        let spec = try XCTUnwrap(catalog.tools.first { $0.id == "base64-decode" })
        XCTAssertEqual(spec.optionBag().string("mode"), "decode")
        XCTAssertEqual(spec.optionBag(userValues: ["mode": .string("encode")]).string("mode"), "encode")
    }
}
