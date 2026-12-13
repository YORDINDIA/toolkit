import Foundation
import XCTest
@testable import ToolKitCore

final class FilesTests: XCTestCase {
    private var engines: [String: any ToolEngine] { FilesPackage.engines() }

    private func run(_ slug: String, _ input: ToolInput) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine for \(slug)")
        return try await engine.run(input)
    }

    private func bag(_ values: [String: OptionValue]) -> OptionBag { OptionBag(values: values) }

    private func file(_ name: String, _ text: String, _ type: String? = nil) -> NamedBytes {
        NamedBytes(name: name, data: Data(text.utf8), typeIdentifier: type)
    }

    // MARK: Factory

    func testFactoryRegistersExactly10FilesSlugs() {
        let expected: Set<String> = [
            "batch-rename", "duplicate-files", "file-compare", "file-inspector",
            "file-size-analyzer", "file-type-detector", "folder-inspector",
            "zip-browser", "zip-create", "zip-tool",
        ]
        XCTAssertEqual(Set(FilesPackage.engines().keys), expected)
        XCTAssertEqual(FilesPackage.engines().count, 10)
    }

    // MARK: ZIP round trip

    func testZipCreateBrowseExtractRoundTripDeflated() async throws {
        let textA = String(repeating: "hello toolkit ", count: 200)
        let textB = String(repeating: "world zip world zip ", count: 150)
        let created = try await run("zip-create", ToolInput(
            slug: "zip-create",
            files: [file("a.txt", textA), file("b.txt", textB)],
            options: bag(["tab": .string("create"), "compression": .string("balanced"), "archiveName": .string("bundle")])))
        XCTAssertEqual(created.files.count, 1)
        XCTAssertEqual(created.files[0].name, "bundle.zip")
        let zipData = created.files[0].data
        XCTAssertEqual([UInt8](zipData.prefix(4)), [0x50, 0x4b, 0x03, 0x04])
        // Deflated archive is smaller than the stored inputs.
        XCTAssertLessThan(zipData.count, textA.utf8.count + textB.utf8.count)

        let browsed = try await run("zip-browser", ToolInput(
            slug: "zip-browser",
            files: [NamedBytes(name: "bundle.zip", data: zipData)]))
        XCTAssertTrue(browsed.text?.contains("a.txt") == true)
        XCTAssertTrue(browsed.text?.contains("Deflated") == true)

        let extracted = try await run("zip-browser", ToolInput(
            slug: "zip-browser",
            files: [NamedBytes(name: "bundle.zip", data: zipData)],
            options: bag(["entry": .string("b.txt")])))
        XCTAssertEqual(extracted.files.count, 1)
        XCTAssertEqual(extracted.files[0].name, "b.txt")
        XCTAssertEqual(extracted.files[0].data, Data(textB.utf8))

        // Extract all through zip-tool re-zips stored.
        let all = try await run("zip-tool", ToolInput(
            slug: "zip-tool",
            files: [NamedBytes(name: "bundle.zip", data: zipData)],
            options: bag(["tab": .string("extract")])))
        XCTAssertEqual(all.files.first?.name, "extracted.zip")
        let reextracted = try await run("zip-tool", ToolInput(
            slug: "zip-tool",
            files: [all.files[0]],
            options: bag(["tab": .string("extract"), "entry": .string("a.txt")])))
        XCTAssertEqual(reextracted.files.first?.data, Data(textA.utf8))
    }

    func testZipStoreRoundTripAndSelectedList() async throws {
        let created = try await run("zip-create", ToolInput(
            slug: "zip-create",
            files: [file("x.txt", "x-content"), file("y.txt", "y-content")],
            options: bag(["compression": .string("store")])))
        XCTAssertEqual(created.files.first?.name, "archive.zip")
        let zipData = created.files[0].data
        let browsed = try await run("zip-tool", ToolInput(
            slug: "zip-tool",
            files: [NamedBytes(name: "archive.zip", data: zipData)],
            options: bag(["tab": .string("browse")])))
        XCTAssertTrue(browsed.text?.contains("Stored") == true)
        let extracted = try await run("zip-tool", ToolInput(
            slug: "zip-tool",
            files: [NamedBytes(name: "archive.zip", data: zipData)],
            options: bag(["tab": .string("extract"), "selected": .list(["x.txt", "y.txt"])])))
        XCTAssertEqual(extracted.files.first?.name, "extracted.zip")
        XCTAssertEqual([UInt8](extracted.files[0].data.prefix(4)), [0x50, 0x4b, 0x03, 0x04])
    }

    func testZipRejectsNonZipAndMissingSelection() async throws {
        do {
            _ = try await run("zip-browser", ToolInput(
                slug: "zip-browser", files: [file("nope.zip", "not a zip at all")]))
            XCTFail("expected throw")
        } catch let error as EngineError {
            XCTAssertEqual(error, .invalidInput(slug: "zip-browser", message: "This archive could not be opened."))
        }
        let created = try await run("zip-create", ToolInput(
            slug: "zip-create", files: [file("a.txt", "aaa")]))
        do {
            _ = try await run("zip-tool", ToolInput(
                slug: "zip-tool", files: [created.files[0]],
                options: bag(["tab": .string("extract"), "selected": .list(["missing.txt"])])))
            XCTFail("expected throw")
        } catch EngineError.invalidInput(let slug, let message) {
            XCTAssertEqual(slug, "zip-tool")
            XCTAssertEqual(message, "No files were selected for extraction.")
        }
    }

    func testZipReaderOpensExternalDeflatedArchive() async throws {
        // Fixture built with Python zipfile (ZIP_DEFLATED), base64-encoded.
        let b64 = "UEsDBBQAAAAIAMQ+jV3lUZ1bFwAAABUAAAANAAAAZXh0L2hlbGxvLnR4dMtIzcnJV0grys9VKKgsycjPU6jKLAAAUEsDBBQAAAAIAMQ+jV0mTAu3GAEAAAAEAAAMAAAAZXh0L2RhdGEuYmluY2BkYmZhZWPn4OTi5uHl4xcQFBIWERUTl5CUkpaRlZNXUFRSVlFVU9fQ1NLW0dXTNzA0MjYxNTO3sLSytrG1s3dwdHJ2cXVz9/D08vbx9fMPCAwKDgkNC4+IjIqOiY2LT0hMSk5JTUvPyMzKzsnNyy8oLCouKS0rr6isqq6pratvaGxqbmlta+/o7Oru6e3rnzBx0uQpU6dNnzFz1uw5c+fNX7Bw0eIlS5ctX7Fy1eo1a9et37Bx0+YtW7dt37Fz1+49e/ftP3Dw0OEjR48dP3Hy1OkzZ8+dv3Dx0uUrV69dv3Hz1u07d+/df/Dw0eMnT589f/Hy1es3b9+9//Dx0+cvX799//Hz1+8/f//9Zxj1/6j/R7D/AVBLAQIUAxQAAAAIAMQ+jV3lUZ1bFwAAABUAAAANAAAAAAAAAAAAAACAAQAAAABleHQvaGVsbG8udHh0UEsBAhQDFAAAAAgAxD6NXSZMC7cYAQAAAAQAAAwAAAAAAAAAAAAAAIABQgAAAGV4dC9kYXRhLmJpblBLBQYAAAAAAgACAHUAAACEAQAAAAA="
        let zipData = try XCTUnwrap(Data(base64Encoded: b64))
        let browsed = try await run("zip-browser", ToolInput(
            slug: "zip-browser", files: [NamedBytes(name: "ext.zip", data: zipData)]))
        XCTAssertTrue(browsed.text?.contains("ext/hello.txt") == true)
        XCTAssertTrue(browsed.text?.contains("Deflated") == true)
        let extracted = try await run("zip-tool", ToolInput(
            slug: "zip-tool", files: [NamedBytes(name: "ext.zip", data: zipData)],
            options: bag(["tab": .string("extract"), "entry": .string("ext/hello.txt")])))
        XCTAssertEqual(extracted.files.first?.name, "hello.txt")
        XCTAssertEqual(String(data: extracted.files[0].data, encoding: .utf8), "hello from python zip")
    }

    func testZipCreateRequiresFiles() async throws {
        do {
            _ = try await run("zip-create", ToolInput(slug: "zip-create", files: []))
            XCTFail("expected throw")
        } catch EngineError.invalidInput(_, let message) {
            XCTAssertEqual(message, "Add files to the archive.")
        }
    }

    // MARK: Batch rename

    func testBatchRenamePlanAndOutputs() async throws {
        let out = try await run("batch-rename", ToolInput(
            slug: "batch-rename",
            files: [file("Photo One.jpg", "one"), file("Photo Two.jpg", "two")],
            options: bag([
                "prefix": .string("img-"),
                "rules": .string("[{\"find\":\"Photo\",\"replace\":\"pic\"}]"),
                "numberPosition": .string("none"),
                "caseMode": .string("lower"),
                "keepExtension": .bool(true),
            ])))
        XCTAssertEqual(out.files.map { $0.name }, ["img-pic one.jpg", "img-pic two.jpg"])
        XCTAssertEqual(out.files.map { String(data: $0.data, encoding: .utf8) }, ["one", "two"])
        XCTAssertEqual(out.text, "Photo One.jpg → img-pic one.jpg\nPhoto Two.jpg → img-pic two.jpg")
    }

    func testBatchRenameNumberingDefaults() async throws {
        let out = try await run("batch-rename", ToolInput(
            slug: "batch-rename",
            files: [file("a.txt", "a"), file("b.txt", "b"), file("c.txt", "c")]))
        XCTAssertEqual(out.files.map { $0.name }, ["a-01.txt", "b-02.txt", "c-03.txt"])
    }

    // MARK: Duplicates, compare, folder

    func testDuplicateDetectionGroupsByHash() async throws {
        let out = try await run("duplicate-files", ToolInput(
            slug: "duplicate-files",
            files: [file("a.txt", "same-content"), file("b.txt", "same-content"), file("c.txt", "unique")]))
        XCTAssertEqual(out.metadata["duplicates"], .number(1))
        XCTAssertEqual(out.metadata["hashed"], .number(3))
        XCTAssertTrue(out.text?.contains("a.txt") == true)
        XCTAssertTrue(out.text?.contains("b.txt") == true)
        XCTAssertFalse(out.text?.contains("c.txt") == true)
    }

    func testNoDuplicatesMessage() async throws {
        let out = try await run("duplicate-files", ToolInput(
            slug: "duplicate-files",
            files: [file("a.txt", "one"), file("b.txt", "two")]))
        XCTAssertEqual(out.text, "No duplicate files found.")
    }

    func testFileCompareIdenticalAndDifferent() async throws {
        let same = try await run("file-compare", ToolInput(
            slug: "file-compare",
            files: [file("a.txt", "hello"), file("b.txt", "hello")]))
        XCTAssertEqual(same.text, "Identical: both files are 5 bytes.")
        XCTAssertEqual(same.metadata["identical"], .string("yes"))

        let diff = try await run("file-compare", ToolInput(
            slug: "file-compare",
            files: [file("a.txt", "line one\nline two\n"), file("b.txt", "line one\nline 2\n")]))
        XCTAssertEqual(diff.metadata["identical"], .string("no"))
        XCTAssertEqual(diff.metadata["firstDiff"], .number(14))
        XCTAssertTrue(diff.text?.contains("First differing byte at offset 14") == true)
        XCTAssertTrue(diff.text?.contains("1 added, 1 removed") == true)
    }

    func testFileCompareRequiresTwoFiles() async throws {
        do {
            _ = try await run("file-compare", ToolInput(
                slug: "file-compare", files: [file("a.txt", "x")]))
            XCTFail("expected throw")
        } catch EngineError.invalidInput(_, let message) {
            XCTAssertEqual(message, "Choose two files to compare.")
        }
    }

    func testFolderInspectorCountsByExtension() async throws {
        let out = try await run("folder-inspector", ToolInput(
            slug: "folder-inspector",
            files: [file("a.txt", "1234"), file("b.txt", "12"), file("c.png", "123456"), file("README", "x")]))
        XCTAssertEqual(out.metadata["files"], .number(4))
        XCTAssertEqual(out.metadata["totalBytes"], .number(13))
        XCTAssertTrue(out.text?.contains("| txt | 2 | 6 |") == true)
        XCTAssertTrue(out.text?.contains("| png | 1 | 6 |") == true)
    }

    func testFolderLimitRejectsOver1000Files() async throws {
        let many = (0..<1001).map { NamedBytes(name: "f\($0).txt", data: Data("x".utf8)) }
        do {
            _ = try await run("folder-inspector", ToolInput(slug: "folder-inspector", files: many))
            XCTFail("expected throw")
        } catch EngineError.tooLarge(let slug, let message) {
            XCTAssertEqual(slug, "folder-inspector")
            XCTAssertTrue(message.contains("1,000"))
        }
    }

    func testFileSizeAnalyzerSortsLargestFirst() async throws {
        let out = try await run("file-size-analyzer", ToolInput(
            slug: "file-size-analyzer",
            files: [file("small.txt", "ab", "text/plain"), file("big.txt", "abcdef", "text/plain")]))
        let text = out.text ?? ""
        XCTAssertLessThan(text.range(of: "big.txt")!.lowerBound, text.range(of: "small.txt")!.lowerBound)
        XCTAssertEqual(out.metadata["totalBytes"], .number(8))
    }

    // MARK: Inspector and type detector

    func testFileInspectorReportsMetadata() async throws {
        let png = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00])
        let out = try await run("file-inspector", ToolInput(
            slug: "file-inspector",
            files: [NamedBytes(name: "img.png", data: png, typeIdentifier: "image/png")]))
        XCTAssertTrue(out.text?.contains("| Detected type | image/png |") == true)
        XCTAssertTrue(out.text?.contains("| Signature | PNG image |") == true)
        XCTAssertEqual(out.metadata["detected"], .string("image/png"))
        XCTAssertTrue(out.preview?.caption == "First 512 bytes")
    }

    func testFileTypeDetectorFixtures() async throws {
        let pdf = file("doc.pdf", "%PDF-1.7\nsome body text here")
        let png = NamedBytes(name: "pic.png", data: Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2]))
        let zip = try await run("zip-create", ToolInput(slug: "zip-create", files: [file("a.txt", "hello")]))
        let zipFile = NamedBytes(name: "a.zip", data: zip.files[0].data)
        let text = file("notes.txt", "plain text notes for detection\nsecond line\n")
        let out = try await run("file-type-detector", ToolInput(
            slug: "file-type-detector", files: [pdf, png, zipFile, text]))
        let body = out.text ?? ""
        XCTAssertTrue(body.contains("doc.pdf: PDF document (application/pdf)"))
        XCTAssertTrue(body.contains("pic.png: PNG image (image/png)"))
        XCTAssertTrue(body.contains("a.zip: ZIP archive (application/zip)"))
        XCTAssertTrue(body.contains("notes.txt: Plain text (text/plain)"))
    }

    func testOfficeZipSniffingByMemberNames() async throws {
        let created = try await run("zip-create", ToolInput(
            slug: "zip-create",
            files: [file("word/document.xml", "<x/>"), file("[Content_Types].xml", "<t/>")]))
        let out = try await run("file-type-detector", ToolInput(
            slug: "file-type-detector",
            files: [NamedBytes(name: "letter.docx", data: created.files[0].data)]))
        XCTAssertTrue(out.text?.contains("application/vnd.openxmlformats-officedocument.wordprocessingml.document") == true)
    }

    func testInspectorRequiresFile() async throws {
        do {
            _ = try await run("file-inspector", ToolInput(slug: "file-inspector", files: []))
            XCTFail("expected throw")
        } catch EngineError.invalidInput(_, let message) {
            XCTAssertEqual(message, "Drop a file to inspect.")
        }
    }
}
