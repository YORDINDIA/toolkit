import Foundation
import XCTest
@testable import ToolKitCore

final class EncodingTests: XCTestCase {
    private var catalog: CatalogFile!
    private var engines: [String: any ToolEngine]!

    override func setUp() {
        catalog = try? CatalogLoader.load()
        engines = EncodingPackage.engines()
    }

    private func spec(_ slug: String) throws -> ToolSpec {
        try XCTUnwrap(catalog.tools.first { $0.id == slug }, slug)
    }

    private func run(_ slug: String, _ text: String? = nil, userValues: [String: OptionValue] = [:]) async throws -> String {
        let engine = try XCTUnwrap(engines[slug], slug)
        let input = ToolInput(slug: slug, text: text, options: try spec(slug).optionBag(userValues: userValues))
        return try await engine.run(input).text ?? ""
    }

    // The engines complete synchronously; block on the async run so
    // assertions can stay in plain test methods.
    private func runBlocking(_ slug: String, _ text: String? = nil, userValues: [String: OptionValue] = [:]) throws -> String {
        final class Box: @unchecked Sendable { var value: Result<String, Error>? }
        let box = Box()
        let semaphore = DispatchSemaphore(value: 0)
        // Off the main queue: the test thread blocks on the semaphore.
        DispatchQueue.global().async {
            Task {
                defer { semaphore.signal() }
                do {
                    box.value = .success(try await self.run(slug, text, userValues: userValues))
                } catch {
                    box.value = .failure(error)
                }
            }
        }
        semaphore.wait()
        return try XCTUnwrap(box.value).get()
    }

    private func assertInvalid(_ slug: String, _ text: String? = nil, userValues: [String: OptionValue] = [:], message: String? = nil) {
        do {
            _ = try runBlocking(slug, text, userValues: userValues)
            XCTFail("expected invalidInput for \(slug)")
        } catch let error as EngineError {
            XCTAssertEqual(error.code, "malformed", "\(slug)")
            if let message {
                XCTAssertEqual(error.errorDescription, message, "\(slug)")
            }
        } catch {
            XCTFail("expected EngineError for \(slug), got \(error)")
        }
    }

    func testFactoryHasAll30Slugs() {
        let expected: Set<String> = [
            "ascii-converter", "ascii-table", "base32-encoder", "base64", "base64-decode",
            "binary-converter", "code-point-converter", "hex-decoder", "hex-encoder",
            "html-decode", "html-entities", "http-headers-reference", "http-status", "mime-lookup",
            "morse-code", "number-base-converter", "octal-converter", "query-string-builder",
            "query-string-parser", "rot13", "timestamp-converter", "unicode-converter",
            "unicode-inspector", "unix-timestamp", "url-cleaner", "url-decoder", "url-encoder",
            "url-parser", "utm-builder", "utm-cleaner",
        ]
        XCTAssertEqual(Set(engines.keys), expected)
    }

    func testHappyPathPerSlug() throws {
        XCTAssertEqual(try runBlocking("ascii-converter", "Hi"), "72 105")
        let asciiTable = try runBlocking("ascii-table")
        XCTAssertTrue(asciiTable.hasPrefix("DEC HEX OCT BIN CHR\n  0  00 000 00000000 ·\n"))
        XCTAssertTrue(asciiTable.contains("\n 65  41 101 01000001 A\n"))
        XCTAssertEqual(asciiTable.split(separator: "\n", omittingEmptySubsequences: false).count, 129)
        XCTAssertEqual(try runBlocking("base32-encoder", "Hi"), "JBUQ====")
        XCTAssertEqual(try runBlocking("base64", "ToolKit"), "VG9vbEtpdA==")
        XCTAssertEqual(try runBlocking("base64-decode", "VG9vbEtpdA=="), "ToolKit")
        XCTAssertEqual(try runBlocking("binary-converter", "Hi"), "01001000 01101001")
        XCTAssertEqual(try runBlocking("code-point-converter", "Aé😀"), "U+0041 U+00E9 U+1F600")
        XCTAssertEqual(try runBlocking("hex-decoder", "4869 20c3a9"), "Hi é")
        XCTAssertEqual(try runBlocking("hex-encoder", "Hi é"), "486920c3a9")
        XCTAssertEqual(try runBlocking("html-decode", "&lt;a &amp; &#65; &#x41; &copy;"), "<a & A A ©")
        XCTAssertEqual(try runBlocking("html-entities", "<a title=\"Bob's\">A & B</a>"),
                       "&lt;a title=&quot;Bob&#39;s&quot;&gt;A &amp; B&lt;/a&gt;")
        XCTAssertEqual(try runBlocking("http-headers-reference", userValues: ["query": .string("accept")]),
                       "Accept: Content types the client can handle.\nAccept-Encoding: Compression algorithms the client supports.")
        XCTAssertEqual(try runBlocking("http-status", userValues: ["query": .string("404")]),
                       "404 Not Found — Resource does not exist.")
        XCTAssertEqual(try runBlocking("mime-lookup", "json"), "json: application/json")
        XCTAssertEqual(try runBlocking("morse-code", "SOS 123"), "... --- ... / .---- ..--- ...--")
        XCTAssertEqual(try runBlocking("number-base-converter", "ff",
                                     userValues: ["value": .string("ff"), "from": .number(16), "to": .number(10)]),
                       "Input (base 16): ff\nbase 2: 11111111\nbase 8: 377\nbase 10: 255\nbase 16: ff\nbase 10: 255")
        XCTAssertEqual(try runBlocking("octal-converter", "Hi"), "110 151")
        XCTAssertEqual(try runBlocking("query-string-builder", "a=hello world\nb=1\nbadline\nc="), "?a=hello+world&b=1&c=")
        XCTAssertEqual(try runBlocking("query-string-parser", "?a=1&b=hello+world&a=2"), "a=1\nb=hello world\na=2")
        XCTAssertEqual(try runBlocking("rot13", "Hello, World!"), "Uryyb, Jbeyq!")
        let timestamp = try runBlocking("timestamp-converter", "1700000000")
        XCTAssertTrue(timestamp.hasPrefix("iso: 2023-11-14T22:13:20.000Z\nunixSeconds: 1700000000\nunixMilliseconds: 1700000000000\nutc: Tue, 14 Nov 2023 22:13:20 GMT\nlocal: "))
        XCTAssertTrue(timestamp.contains("2023"))
        XCTAssertEqual(try runBlocking("unicode-converter", "Aé"), "\\u0041\\u00e9")
        XCTAssertEqual(try runBlocking("unicode-converter", "😀"), "\\u003d\\u0200")
        XCTAssertEqual(try runBlocking("unicode-inspector", "Aé😀 "),
                       "   0  A\tU+0041\t41\tletter\n   1  é\tU+00E9\tC3 A9\tletter\n   2  😀\tU+1F600\tF0 9F 98 80\tsymbol\n   3   \tU+0020\t20\twhitespace")
        XCTAssertEqual(try runBlocking("unix-timestamp", "1700000000"), "1700000000\n1700000000000\n2023-11-14T22:13:20.000Z")
        XCTAssertEqual(try runBlocking("url-cleaner", "https://example.com/?utm_source=x&a=1&fbclid=zz&gclid=yy"),
                       "https://example.com/?a=1")
        XCTAssertEqual(try runBlocking("url-decoder", "a+b%2Fc"), "a+b/c")
        XCTAssertEqual(try runBlocking("url-encoder", "a/b+c?&= !'()"), "a%2Fb%2Bc%3F%26%3D%20!'()")
        XCTAssertEqual(try runBlocking("url-parser", "https://user:pass@example.com:8080/a b?q=1&q=2#frag"),
                       "href: https://user:pass@example.com:8080/a%20b?q=1&q=2#frag\nprotocol: https:\nhostname: example.com\nhost: example.com:8080\nport: 8080\npathname: /a%20b\nsearch: ?q=1&q=2\nhash: #frag\nusername: user\npassword: ***\nparams: {\"q\":\"2\"}")
        XCTAssertEqual(try runBlocking("utm-builder", "source=Newsletter\nmedium=Email\ncampaign=Spring Sale\nurl=https://example.com/page?x=1"),
                       "https://example.com/page?x=1&utm_source=Newsletter&utm_medium=Email&utm_campaign=Spring+Sale")
        XCTAssertEqual(try runBlocking("utm-cleaner", "https://example.com/?utm_source=x&a=1&fbclid=zz"),
                       "https://example.com/?a=1&fbclid=zz")
    }

    func testRoundTrips() throws {
        let decode: [String: OptionValue] = ["direction": .string("decode")]
        let value = "ToolKit é 🌍"
        XCTAssertEqual(try runBlocking("base64-decode", try runBlocking("base64", value)), value)
        XCTAssertEqual(try runBlocking("hex-decoder", try runBlocking("hex-encoder", value)), value)
        XCTAssertEqual(try runBlocking("base32-encoder", try runBlocking("base32-encoder", value), userValues: decode), value)
        XCTAssertEqual(try runBlocking("url-decoder", try runBlocking("url-encoder", value)), value)
        XCTAssertEqual(try runBlocking("rot13", try runBlocking("rot13", value)), value)
        XCTAssertEqual(try runBlocking("morse-code", try runBlocking("morse-code", "SOS 123"), userValues: decode), "SOS 123")
        XCTAssertEqual(try runBlocking("binary-converter", try runBlocking("binary-converter", "Hi"), userValues: decode), "Hi")
        XCTAssertEqual(try runBlocking("ascii-converter", try runBlocking("ascii-converter", "Hi"), userValues: decode), "Hi")
        XCTAssertEqual(try runBlocking("octal-converter", try runBlocking("octal-converter", "Hi"), userValues: decode), "Hi")
        XCTAssertEqual(try runBlocking("unicode-converter", try runBlocking("unicode-converter", "Aé"), userValues: decode), "Aé")
        XCTAssertEqual(try runBlocking("code-point-converter", try runBlocking("code-point-converter", "Aé😀"), userValues: decode), "Aé😀")
    }

    func testBase64WhitespaceAndBOMContract() throws {
        XCTAssertEqual(try runBlocking("base64-decode", "VG9v bEtp\ndA=="), "ToolKit")
        XCTAssertEqual(try runBlocking("base64-decode", "\u{feff}data:text/plain;base64,T\u{feff}W\u{2028}E=\u{3000}"), "Ma")
        XCTAssertEqual(try runBlocking("base64-decode", "Y\u{2000}Q\u{2029}=\u{a0}="), "a")
        let bomOutput = try runBlocking("base64-decode", "77u/77u/QQ==")
        XCTAssertEqual(Array(bomOutput.utf8), [239, 187, 191, 65])
        XCTAssertEqual(Array(try runBlocking("base64-decode", "/w==").utf8), Array("�".utf8))
        XCTAssertEqual(try runBlocking("base64-decode", "T\u{feff}WE="), "Ma")
        assertInvalid("base64-decode", "T\u{85}WE=", message: "Invalid Base64 characters, length, or padding.")
        assertInvalid("base64-decode", "T\u{180e}WE=")
        assertInvalid("base64-decode", "VG9v*")
        assertInvalid("base64-decode", "YQ")
        assertInvalid("base64-decode", "QQ=A")
    }

    func testModeOverrides() throws {
        XCTAssertEqual(try runBlocking("base64", "VG9vbEtpdA==", userValues: ["mode": .string("decode")]), "ToolKit")
        XCTAssertEqual(try runBlocking("base64", "ToolKit", userValues: ["dataUrl": .bool(true)]), "data:text/plain;base64,VG9vbEtpdA==")
        XCTAssertEqual(try runBlocking("url-encoder", "https://example.org/a b?q=🌍+#x", userValues: ["mode": .string("uri")]),
                       "https://example.org/a%20b?q=%F0%9F%8C%8D+#x")
        XCTAssertEqual(try runBlocking("url-decoder", "https://example.org/a%20b%3Fq=%E2%9C%93", userValues: ["mode": .string("uri")]),
                       "https://example.org/a b%3Fq=✓")
        XCTAssertEqual(try runBlocking("query-string-builder", "a=hello world", userValues: ["spaceEncoding": .string("%20")]),
                       "?a=hello%20world")
        XCTAssertEqual(try runBlocking("morse-code", "... --- ...", userValues: ["direction": .string("decode")]), "SOS")
    }

    func testMalformedCases() {
        assertInvalid("base64-decode", "TQ=", message: "Invalid Base64 characters, length, or padding.")
        assertInvalid("url-decoder", "incomplete%", message: "Invalid percent encoding or UTF-8.")
        assertInvalid("url-decoder", "%F0%9F")
        assertInvalid("url-decoder", "%ED%A0%80")
        assertInvalid("hex-decoder", "zz", message: "Invalid hex: use pairs of hexadecimal digits.")
        assertInvalid("hex-decoder", "486")
        assertInvalid("base32-encoder", "NBU1", userValues: ["direction": .string("decode")],
                            message: "Invalid Base32 character \"1\".")
        assertInvalid("binary-converter", "256", userValues: ["direction": .string("decode")],
                            message: "Invalid byte value \"256\".")
        assertInvalid("ascii-converter", "abc", userValues: ["direction": .string("decode")],
                            message: "Invalid byte value \"abc\".")
        assertInvalid("unicode-converter", "hello", userValues: ["direction": .string("decode")],
                            message: "No Unicode escapes or code points found.")
        assertInvalid("code-point-converter", "hello", userValues: ["direction": .string("decode")],
                            message: "No Unicode escapes or code points found.")
        assertInvalid("html-decode", "&#x110000;", message: "Invalid code point 1114112")
        assertInvalid("url-parser", "not a url", message: "Invalid URL: Invalid URL")
        assertInvalid("url-cleaner", "not a url", message: "Invalid URL: Invalid URL")
        assertInvalid("timestamp-converter", "garbage!!", message: "Cannot parse timestamp \"garbage!!\".")
        assertInvalid("unix-timestamp", "garbage!!", message: "Cannot parse timestamp \"garbage!!\".")
        assertInvalid("utm-builder", "", message: "A base URL is required.")
        assertInvalid("utm-builder", "url=not a url", message: "Invalid base URL: Invalid URL")
        assertInvalid("number-base-converter", "zz",
                            userValues: ["value": .string("zz"), "from": .number(10), "to": .number(16)],
                            message: "Digit \"z\" is not valid in base 10.")
        assertInvalid("mime-lookup", nil, message: "Text input is required.")
        assertInvalid("hex-encoder", nil, message: "Text input is required.")
    }

    func testTableFallbacksAndQuerySemantics() throws {
        let allStatus = try runBlocking("http-status", "notfoundxyz")
        XCTAssertEqual(allStatus.split(separator: "\n").count, 28)
        XCTAssertTrue(allStatus.contains("418 I'm a teapot"))
        XCTAssertEqual(try runBlocking("mime-lookup", ".txt"), "No MIME type found.")
        XCTAssertEqual(try runBlocking("mime-lookup", "text/plain"), "txt: text/plain")
        XCTAssertEqual(try runBlocking("html-decode", "&unknown; &AMP;"), "&unknown; &AMP;")
        XCTAssertEqual(try runBlocking("timestamp-converter", "1700000000000"),
                       try runBlocking("timestamp-converter", "1700000000"))
        XCTAssertEqual(try runBlocking("timestamp-converter", "2023-11-14T22:13:20.000Z"),
                       try runBlocking("timestamp-converter", "1700000000"))
        XCTAssertEqual(try runBlocking("unix-timestamp", "2023-11-14T22:13:20.000Z"),
                       "1700000000\n1700000000000\n2023-11-14T22:13:20.000Z")
        XCTAssertEqual(try runBlocking("number-base-converter", "-101.1",
                                     userValues: ["value": .string("-101.1"), "from": .number(2), "to": .number(10)]),
                       "Input (base 2): -101.1\nbase 2: -101.1\nbase 8: -5.4\nbase 10: -5.5\nbase 16: -5.8\nbase 10: -5.5")
    }

    func testLimits() throws {
        let atLimit = String(repeating: "a", count: LocalTool.limit)
        _ = try runBlocking("base64", atLimit)
        do {
            _ = try runBlocking("base64", atLimit + "a")
            XCTFail("expected tooLarge")
        } catch let error as EngineError {
            XCTAssertEqual(error.code, "too-large")
        }
        do {
            _ = try runBlocking("hex-encoder", String(repeating: "a", count: 10 * 1024 * 1024 + 1))
            XCTFail("expected tooLarge")
        } catch let error as EngineError {
            XCTAssertEqual(error.code, "too-large")
        }
    }
}
