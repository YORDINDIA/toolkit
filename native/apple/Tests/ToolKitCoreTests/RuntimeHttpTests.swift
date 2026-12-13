import Foundation
import XCTest
@testable import ToolKitCore

final class RuntimeHttpTests: XCTestCase {
    private var engines: [String: any ToolEngine] { RuntimeHttpPackage.engines() }

    private func run(_ slug: String, text: String? = nil, options: [String: OptionValue] = [:]) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug])
        return try await engine.run(ToolInput(slug: slug, text: text, options: OptionBag(values: options)))
    }

    private func generatorOptions() -> [String: OptionValue] {
        [
            "url": .string("https://example.com"),
            "method": .string("POST"),
            "headers": .string("Accept: application/json"),
            "body": .string("{\"a\":1}"),
            "json": .bool(true),
        ]
    }

    func testEngineCount12() {
        XCTAssertEqual(engines.count, 12)
        XCTAssertEqual(Set(engines.keys), [
            "axios-generator", "browser-info", "css-playground", "curl-converter",
            "curl-generator", "fetch-generator", "html-playground", "http-client",
            "httpie-generator", "javascript-playground", "keyboard-tester", "user-agent",
        ])
    }

    // MARK: Generators (golden strings from web templates)

    func testCurlGenerator() async throws {
        let out = try await run("curl-generator", options: generatorOptions())
        XCTAssertEqual(out.text, "curl -X POST 'https://example.com' -H 'Accept: application/json' -H 'Content-Type: application/json' -d '{\"a\":1}'")
        XCTAssertEqual(out.metadata["method"], .string("POST"))
        XCTAssertEqual(out.metadata["headerCount"], .number(2))
    }

    func testFetchGenerator() async throws {
        let out = try await run("fetch-generator", options: generatorOptions())
        let expected = """
        const response = await fetch("https://example.com", {
          method: "POST",
          headers: {
            "Accept": "application/json",
            "Content-Type": "application/json"
          },
          body: "{\\"a\\":1}"
        });
        const data = await response.json();
        console.log(data);
        """
        XCTAssertEqual(out.text, expected)
    }

    func testAxiosGenerator() async throws {
        let out = try await run("axios-generator", options: generatorOptions())
        let expected = """
        import axios from "axios";

        const response = await axios({
          "method": "post",
          "url": "https://example.com",
          "headers": {
            "Accept": "application/json",
            "Content-Type": "application/json"
          },
          "data": "{\\"a\\":1}"
        });
        console.log(response.data);
        """
        XCTAssertEqual(out.text, expected)
    }

    func testHttpieGenerator() async throws {
        let out = try await run("httpie-generator", options: generatorOptions())
        XCTAssertEqual(out.text, "http post https://example.com Accept:application/json Content-Type:application/json --raw '{\"a\":1}'")
    }

    func testGeneratorGetNoBody() async throws {
        let out = try await run("curl-generator", options: [
            "url": .string("https://example.com"), "method": .string("GET"),
        ])
        XCTAssertEqual(out.text, "curl -X GET 'https://example.com'")
    }

    func testGeneratorMissingURLThrows() async {
        do {
            _ = try await run("fetch-generator", options: ["method": .string("GET")])
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        } catch { XCTFail("wrong error type: \(error)") }
    }

    func testGeneratorAuthOption() async throws {
        let out = try await run("curl-generator", options: [
            "url": .string("https://example.com"), "method": .string("GET"),
            "username": .string("u"), "password": .string("p"),
        ])
        // base64("u:p") == "dTpw"
        XCTAssertTrue(out.text?.contains("-H 'Authorization: Basic dTpw'") ?? false)
    }

    // MARK: curl-converter

    func testCurlConverterRoundTripFetch() async throws {
        let curl = "curl -X POST 'https://example.com/api' -H 'Accept: application/json' -H 'Content-Type: application/json' -d '{\"a\":1}'"
        let out = try await run("curl-converter", text: curl)
        XCTAssertEqual(out.metadata["method"], .string("POST"))
        XCTAssertEqual(out.metadata["url"], .string("https://example.com/api"))
        XCTAssertEqual(out.metadata["body"], .string("{\"a\":1}"))
        XCTAssertTrue(out.text?.contains("fetch(\"https://example.com/api\"") ?? false)
        XCTAssertTrue(out.text?.contains("\"Accept\": \"application/json\"") ?? false)
    }

    func testCurlConverterTargets() async throws {
        let curl = "curl -X GET 'https://example.com' -H 'Accept: application/json'"
        let axios = try await run("curl-converter", text: curl, options: ["target": .string("axios")])
        XCTAssertTrue(axios.text?.contains("axios") ?? false)
        let python = try await run("curl-converter", text: curl, options: ["target": .string("python")])
        XCTAssertTrue(python.text?.contains("requests.get") ?? false)
        let go = try await run("curl-converter", text: curl, options: ["target": .string("go")])
        XCTAssertTrue(go.text?.contains("http.NewRequest") ?? false)
        let php = try await run("curl-converter", text: curl, options: ["target": .string("php")])
        XCTAssertTrue(php.text?.contains("curl_init") ?? false)
        let regenerated = try await run("curl-converter", text: curl, options: ["target": .string("curl")])
        XCTAssertEqual(regenerated.text, curl)
    }

    func testCurlConverterNoURLThrows() async {
        do {
            _ = try await run("curl-converter", text: "curl -X GET")
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        } catch { XCTFail("wrong error type: \(error)") }
    }

    // MARK: http-client with stub transport

    func testHttpClient200JSON() async throws {
        let stub = StubTransport(status: 200, body: "{\"ok\":true}",
                                 headers: ["Content-Type": "application/json"])
        let engine = HttpClientEngine(transport: stub)
        let out = try await engine.run(ToolInput(slug: "http-client", options: OptionBag(values: [
            "url": .string("https://example.com/api"), "method": .string("GET"),
        ])))
        XCTAssertTrue(out.text?.contains("Status: 200") ?? false)
        XCTAssertTrue(out.text?.contains("{\"ok\":true}") ?? false)
        XCTAssertEqual(out.metadata["statusCode"], .number(200))
        XCTAssertEqual(out.metadata["method"], .string("GET"))
    }

    func testHttpClientErrorStatusIsOutputNotError() async throws {
        let stub = StubTransport(status: 404, body: "not found", headers: [:])
        let engine = HttpClientEngine(transport: stub)
        let out = try await engine.run(ToolInput(slug: "http-client", options: OptionBag(values: [
            "url": .string("https://example.com/missing"), "method": .string("GET"),
        ])))
        XCTAssertEqual(out.metadata["statusCode"], .number(404))
        XCTAssertTrue(out.notice?.contains("404") ?? false)
    }

    func testHttpClientInvalidURLThrows() async {
        let engine = HttpClientEngine(transport: StubTransport(status: 200, body: "", headers: [:]))
        do {
            _ = try await engine.run(ToolInput(slug: "http-client", options: OptionBag(values: [
                "url": .string("not a url"), "method": .string("GET"),
            ])))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        } catch { XCTFail("wrong error type: \(error)") }
    }

    func testHttpClientTimeoutThrowsTyped() async {
        let engine = HttpClientEngine(transport: TimeoutTransport())
        do {
            _ = try await engine.run(ToolInput(slug: "http-client", options: OptionBag(values: [
                "url": .string("https://example.com"), "method": .string("GET"),
            ])))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
            XCTAssertTrue(e.errorDescription?.contains("timed out") ?? false)
        } catch { XCTFail("wrong error type: \(error)") }
    }

    // MARK: user-agent

    func testUserAgentChrome() async throws {
        let out = try await run("user-agent", text: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
        XCTAssertEqual(out.metadata["browser"], .string("Chrome"))
        XCTAssertEqual(out.metadata["version"], .string("126.0.0.0"))
        XCTAssertEqual(out.metadata["os"], .string("macOS"))
        XCTAssertEqual(out.metadata["engine"], .string("WebKit / Blink"))
        XCTAssertEqual(out.metadata["device"], .string("Desktop"))
    }

    func testUserAgentSafariIPhone() async throws {
        let out = try await run("user-agent", text: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1")
        XCTAssertEqual(out.metadata["browser"], .string("Safari"))
        XCTAssertEqual(out.metadata["version"], .string("17.5"))
        XCTAssertEqual(out.metadata["os"], .string("iOS"))
        XCTAssertEqual(out.metadata["device"], .string("Mobile"))
    }

    func testUserAgentFirefox() async throws {
        let out = try await run("user-agent", text: "Mozilla/5.0 (X11; Linux x86_64; rv:127.0) Gecko/20100101 Firefox/127.0")
        XCTAssertEqual(out.metadata["browser"], .string("Firefox"))
        XCTAssertEqual(out.metadata["version"], .string("127.0"))
        XCTAssertEqual(out.metadata["os"], .string("Linux"))
        XCTAssertEqual(out.metadata["engine"], .string("Gecko"))
    }

    func testUserAgentEmptyThrows() async {
        do {
            _ = try await run("user-agent", text: "  ")
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        } catch { XCTFail("wrong error type: \(error)") }
    }

    // MARK: browser-info

    func testBrowserInfo() async throws {
        let out = try await run("browser-info")
        XCTAssertTrue(out.text?.contains("appVersion:") ?? false)
        XCTAssertTrue(out.text?.contains("osVersion:") ?? false)
        XCTAssertTrue(out.text?.contains("processorCount:") ?? false)
        XCTAssertTrue(out.notice?.contains("cannot impersonate") ?? false)
    }

    // MARK: playgrounds (no execution)

    func testPlaygroundsReturnSourceUnchangedWithNotice() async throws {
        let html = "<h1>Hello</h1>\n<p>Hi</p>\n"
        let out = try await run("html-playground", text: html, options: ["mode": .string("code")])
        XCTAssertEqual(out.text, html)
        XCTAssertTrue(out.notice?.contains("No in-app execution") ?? false)
        XCTAssertEqual(out.metadata["language"], .string("html"))
        guard case .string(let handoff) = out.metadata["safariHandoff"] else { XCTFail("safariHandoff"); return }
        XCTAssertTrue(handoff.contains("Safari"))
        XCTAssertNil(out.preview?.html)
    }

    func testCSSPlaygroundNormalizesCRLFAndTrailingSpace() async throws {
        let out = try await run("css-playground", text: "h1 { color: red; }  \r\np { margin: 0; }\r\n")
        XCTAssertEqual(out.text, "h1 { color: red; }\np { margin: 0; }\n")
        XCTAssertTrue(out.notice?.contains("No in-app execution") ?? false)
        XCTAssertEqual(out.metadata["language"], .string("css"))
    }

    func testJSPlaygroundDoesNotExecute() async throws {
        let src = "console.log(1 + 1);\n"
        let out = try await run("javascript-playground", text: src)
        XCTAssertEqual(out.text, src)
        XCTAssertTrue(out.text?.contains("console.log(1 + 1)") ?? false)
        XCTAssertNil(out.preview?.html)
        XCTAssertEqual(out.metadata["language"], .string("javascript"))
    }

    // MARK: keyboard-tester

    func testKeyboardJSONEvents() async throws {
        let json = """
        [{"type":"keydown","key":"a","code":"KeyA","keyCode":65,"location":0,"ctrlKey":false,"metaKey":true,"altKey":false,"shiftKey":false},
         {"type":"keydown","key":"b","code":"KeyB","keyCode":66,"location":0,"ctrlKey":false,"metaKey":false,"altKey":false,"shiftKey":true},
         {"type":"keyup","key":"b","code":"KeyB","keyCode":66,"location":0,"ctrlKey":false,"metaKey":false,"altKey":false,"shiftKey":false}]
        """
        let out = try await run("keyboard-tester", text: json)
        XCTAssertEqual(out.metadata["eventCount"], .number(3))
        XCTAssertEqual(out.metadata["lastKey"], .string("b"))
        XCTAssertEqual(out.metadata["lastCode"], .string("KeyB"))
        XCTAssertEqual(out.metadata["sequence"], .string("ab"))
        XCTAssertTrue(out.text?.contains("Last key: b") ?? false)
    }

    func testKeyboardJSONLinesAndPlainAndTSV() async throws {
        let lines = "{\"key\":\"x\",\"code\":\"KeyX\",\"keyCode\":88}\n{\"key\":\"y\",\"code\":\"KeyY\",\"keyCode\":89}"
        let out1 = try await run("keyboard-tester", text: lines)
        XCTAssertEqual(out1.metadata["eventCount"], .number(2))
        XCTAssertEqual(out1.metadata["sequence"], .string("xy"))

        let plain = "key=a code=KeyA keyCode=65 ctrl=true"
        let out2 = try await run("keyboard-tester", text: plain)
        XCTAssertEqual(out2.metadata["ctrl"], .bool(true))
        XCTAssertEqual(out2.metadata["lastCode"], .string("KeyA"))

        let tsv = "10:00:01\tkeydown\tkey=Enter\tcode=Enter"
        let out3 = try await run("keyboard-tester", text: tsv)
        XCTAssertEqual(out3.metadata["lastKey"], .string("Enter"))
        XCTAssertEqual(out3.metadata["lastCode"], .string("Enter"))
    }

    func testKeyboardNoEventsReturnsShortcuts() async throws {
        let out = try await run("keyboard-tester")
        XCTAssertEqual(out.metadata["eventCount"], .number(0))
        XCTAssertTrue(out.text?.contains("Event count: 0") ?? false)
        XCTAssertTrue(out.text?.contains("Command palette") ?? false)
    }

    func testTextTooLargeThrows() async {
        let big = String(repeating: "a", count: 10 * 1024 * 1024 + 1)
        do {
            _ = try await run("user-agent", text: big)
            XCTFail("expected tooLarge")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "too-large")
        } catch { XCTFail("wrong error type: \(error)") }
    }
}

// MARK: Stubs

private struct StubTransport: RuntimeHTTPTransport {
    let status: Int
    let body: String
    let headers: [String: String]

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
        )!
        let data = Data(body.utf8)
        // Set expectedContentLength indirectly via Content-Length header consumer defaults to -1; fine.
        _ = data
        return (data, response)
    }
}

private struct TimeoutTransport: RuntimeHTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.timedOut)
    }
}
