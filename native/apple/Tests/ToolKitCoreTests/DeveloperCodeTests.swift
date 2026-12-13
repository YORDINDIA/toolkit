import Foundation
import ImageIO
import XCTest
@testable import ToolKitCore

// Regex support matrix exercised below:
// - supported: flags g/i/m/s/u (u accepted, ICU runs in Unicode mode), d (ignored)
// - $n, $&, $$, $`, $', $<name> JS replacement syntax translated manually
// - unsupported (invalidInput naming the construct): lookbehind (?<= (?<!,
//   sticky flag y, unicodeSets flag v, unknown \p{...} property escapes
// YAML gaps exercised below: anchors (&a), aliases (*a), tags (!!str), and
// merge keys (<<) throw `unsupported`; everything else is parsed/emitted.

final class DeveloperCodeTests: XCTestCase {
    private var engines: [String: any ToolEngine] { DeveloperCodePackage.engines() }

    // Synchronous wrappers so XCTAssertEqual autoclosures can use them.
    private func run(_ slug: String, _ text: String? = nil,
                     options: [String: OptionValue] = [:],
                     files: [NamedBytes] = []) throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine for \(slug)")
        let input = ToolInput(slug: slug, text: text, files: files,
                              options: OptionBag(values: options))
        var result: Result<ToolOutput, Error>? = nil
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            do {
                result = .success(try await engine.run(input))
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return try result!.get()
    }

    private func text(_ slug: String, _ input: String? = nil,
                      options: [String: OptionValue] = [:]) throws -> String {
        try run(slug, input, options: options).text ?? ""
    }

    func testFactoryKeys() {
        let expected: Set<String> = [
            "camel-case", "constant-case", "dot-case", "kebab-case", "lowercase", "pascal-case",
            "path-case", "sentence-case", "slug-generator", "snake-case", "title-case", "uppercase",
            "code-to-image", "og-image-maker", "color-tools", "contrast-checker", "cron-helper",
            "diff-checker", "hex-viewer", "conventional-commit", "git-branch-name",
            "gitignore-generator", "whitespace-visualizer", "css-formatter", "css-minifier",
            "html-formatter", "html-minifier", "git-commands", "github-url-parser",
            "semver-calculator", "semver-parser", "mock-json", "clamp-generator", "golden-ratio",
            "grid-calculator", "px-to-rem", "viewport-calculator", "regex-escape", "regex-library",
            "regex-match-extractor", "regex-splitter", "regex-tester", "sql-formatter",
            "sql-in-clause", "sql-insert-generator", "sql-minifier", "chmod-calculator",
            "cidr-splitter", "ip-converter", "ip-range-to-cidr", "ipv6-calculator",
            "subnet-calculator", "nanoid-generator", "uuid-generator", "xml-formatter",
            "xml-validator", "yaml-formatter",
        ]
        XCTAssertEqual(expected.count, 57)
        XCTAssertEqual(Set(engines.keys), expected)
    }

    // MARK: Case conversion

    func testCaseConverters() async throws {
        XCTAssertEqual(try text("camel-case", "hello_world-fooBar"), "helloWorldFooBar")
        XCTAssertEqual(try text("pascal-case", "hello world"), "HelloWorld")
        XCTAssertEqual(try text("snake-case", "XMLHttpRequest"), "xml_http_request")
        XCTAssertEqual(try text("kebab-case", "helloWorld"), "hello-world")
        XCTAssertEqual(try text("constant-case", "hello world"), "HELLO_WORLD")
        XCTAssertEqual(try text("dot-case", "helloWorld"), "hello.world")
        XCTAssertEqual(try text("path-case", "helloWorld"), "hello/world")
        XCTAssertEqual(try text("lowercase", "AbC!"), "abc!")
        XCTAssertEqual(try text("uppercase", "AbC!"), "ABC!")
        XCTAssertEqual(try text("title-case", "hello WORLD"), "Hello World")
        XCTAssertEqual(try text("sentence-case", "hello WORLD"), "Hello world")
        XCTAssertEqual(try text("slug-generator", "Hello, World! 2024"), "hello-world-2024")
        // No words at all: web returns "" even for lower/upper.
        XCTAssertEqual(try text("lowercase", "!!!"), "")
        XCTAssertEqual(try text("camel-case", "ABCDef"), "abcDef")
    }

    func testWhitespaceVisualizer() async throws {
        XCTAssertEqual(try text("whitespace-visualizer", "a b\tc\nd"), "a·b→c␊d")
    }

    // MARK: Git helpers

    func testGitTools() async throws {
        XCTAssertEqual(try text("git-commands", "stash"),
                       "git stash — Save uncommitted changes for later.")
        let all = try text("git-commands", "")
        XCTAssertTrue(all.contains("git status"))
        XCTAssertTrue(try text("gitignore-generator", "")
            .hasPrefix("# Node\nnode_modules/\ndist/\n.env\n*.log\n.npm/\n\n# OS\n"))
        await XCTAssertThrowsDevCode("gitignore-generator", options: ["templates": .string("Nope")]) { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("Unknown gitignore template")
        }
        XCTAssertEqual(try text("conventional-commit", "add login", options: [
            "type": .string("feat"), "scope": .string("auth"), "breaking": .bool(true),
        ]), "feat(auth)!: add login\n")
        XCTAssertEqual(try text("git-branch-name", "Fix Login Bug!", options: [
            "ticket": .string("PROJ-123"), "prefix": .string("feature"),
        ]), "feature/proj123/fix-login-bug")
    }

    func testGithubURLParser() async throws {
        let out = try text("github-url-parser",
                                 "https://github.com/apple/swift/tree/main/Sources/ToolKitCore")
        XCTAssertTrue(out.contains("owner: apple"))
        XCTAssertTrue(out.contains("repo: swift"))
        XCTAssertTrue(out.contains("ref: main"))
        XCTAssertTrue(out.contains("path: Sources/ToolKitCore"))
        XCTAssertTrue(out.contains("clone: https://github.com/apple/swift.git"))
        XCTAssertTrue(out.contains("raw: https://raw.githubusercontent.com/apple/swift/main/Sources/ToolKitCore"))
    }

    // MARK: SemVer

    func testSemver() async throws {
        XCTAssertEqual(try text("semver-parser", "v1.2.3-alpha.1+build.5"),
                       "Major: 1\nMinor: 2\nPatch: 3\nPre-release: alpha.1\nBuild: build.5")
        XCTAssertEqual(try text("semver-calculator", "1.2.3", options: ["bump": .string("minor")]),
                       "version: 1.2.3\nbumped: 1.3.0")
        // Release outranks prerelease; numeric identifiers compare numerically
        // against numeric ones and lexically against alphanumeric ones.
        XCTAssertEqual(try text("semver-calculator", "1.0.0-alpha", options: ["compare": .string("1.0.0")]),
                       "version: 1.0.0-alpha\ncomparison: -1")
        XCTAssertEqual(try text("semver-calculator", "1.0.0-alpha.1", options: ["compare": .string("1.0.0-alpha.beta")]),
                       "version: 1.0.0-alpha.1\ncomparison: -1")
        XCTAssertEqual(try text("semver-calculator", "1.0.0", options: ["compare": .string("2.0.0")]),
                       "version: 1.0.0\ncomparison: -1")
        // Web compareSemVer treats a longer prerelease list as smaller when
        // prefixes match; asserted here to pin the ported web behavior.
        XCTAssertEqual(try text("semver-calculator", "1.0.0-alpha.1", options: ["compare": .string("1.0.0-alpha")]),
                       "version: 1.0.0-alpha.1\ncomparison: -1")
        XCTAssertEqual(try text("semver-calculator", "1.4.2", options: ["range": .string("^1.2.0")]),
                       "version: 1.4.2\nsatisfies: true")
        XCTAssertEqual(try text("semver-calculator", "2.0.0", options: ["range": .string("^1.2.0")]),
                       "version: 2.0.0\nsatisfies: false")
        XCTAssertEqual(try text("semver-calculator", "1.2.9", options: ["range": .string("~1.2.0")]),
                       "version: 1.2.9\nsatisfies: true")
        await XCTAssertThrowsDevCode("semver-parser", text: "1.2") { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("Invalid semantic version")
        }
    }

    // MARK: Cron

    func testCronHelper() async throws {
        let out = try text("cron-helper", "0 9 * * *", options: [
            "from": .string("2024-01-15T08:00:00Z"),
            "timeZone": .string("UTC"),
            "count": .number(2),
        ])
        XCTAssertTrue(out.contains("minute: 0"))
        XCTAssertTrue(out.contains("2024-01-15T09:00:00.000Z"))
        XCTAssertTrue(out.contains("2024-01-16T09:00:00.000Z"))
        let ranged = try text("cron-helper", "*/15 9-10 * * *", options: [
            "from": .string("2024-01-15T08:50:00Z"),
            "timeZone": .string("UTC"),
            "count": .number(3),
        ])
        XCTAssertTrue(ranged.contains("2024-01-15T09:00:00.000Z"))
        XCTAssertTrue(ranged.contains("2024-01-15T09:15:00.000Z"))
        XCTAssertTrue(ranged.contains("2024-01-15T09:30:00.000Z"))
    }

    func testCronDSTSpringForward() async throws {
        // America/New_York springs forward 2024-03-10 02:00 -> 03:00, so
        // 02:30 does not occur that day; the next run is 2024-03-11 02:30 EDT.
        let out = try text("cron-helper", "30 2 * * *", options: [
            "from": .string("2024-03-09T17:00:00Z"),
            "timeZone": .string("America/New_York"),
            "count": .number(1),
        ])
        XCTAssertTrue(out.contains("2024-03-11T06:30:00.000Z"), out)
    }

    func testCronDSTFallBack() async throws {
        // 2024-11-03 01:30 occurs twice in America/New_York (EDT then EST).
        let out = try text("cron-helper", "30 1 * * *", options: [
            "from": .string("2024-11-02T16:00:00Z"),
            "timeZone": .string("America/New_York"),
            "count": .number(2),
        ])
        XCTAssertTrue(out.contains("2024-11-03T05:30:00.000Z"), out)
        XCTAssertTrue(out.contains("2024-11-03T06:30:00.000Z"), out)
    }

    // MARK: Diff

    func testDiffChecker() async throws {
        let out = try run("diff-checker", "one\ntwo\nthree", options: [
            "second": .string("one\n2\nthree"),
        ])
        XCTAssertEqual(out.text, "  one\n- two\n+ 2\n  three")
        XCTAssertEqual(out.metadata["added"], .number(1))
        XCTAssertEqual(out.metadata["removed"], .number(1))
        // On an LCS tie the web walk removes the left line first.
        let tie = try run("diff-checker", "a\nb", options: ["second": .string("b\na")])
        XCTAssertEqual(tie.text, "- a\n  b\n+ a")
    }

    // MARK: Color

    func testColorTools() async throws {
        let out = try text("color-tools", "#3366cc")
        XCTAssertTrue(out.contains("HEX: #3366cc"), out)
        XCTAssertTrue(out.contains("RGB: rgb(51, 102, 204)"), out)
        XCTAssertTrue(out.contains("HSL: hsl(220, 60%, 50%)"), out)
        XCTAssertTrue(out.contains("HSV: hsv(220, 75%, 80%)"), out)
        XCTAssertTrue(out.contains("OKLCH: oklch("), out)
        let viaOption = try text("color-tools", options: ["color": .string("#ff0000")])
        XCTAssertTrue(viaOption.contains("HEX: #ff0000"))
    }

    func testContrastChecker() async throws {
        let out = try text("contrast-checker", options: [
            "foreground": .string("#000000"), "background": .string("#ffffff"),
        ])
        XCTAssertTrue(out.contains("Contrast ratio: 21:1"), out)
        XCTAssertTrue(out.contains("AA normal text (4.5:1): PASS"))
        let low = try text("contrast-checker", options: [
            "foreground": .string("#ffffff"), "background": .string("#ffffff"),
        ])
        XCTAssertTrue(low.contains("Contrast ratio: 1:1"))
        XCTAssertTrue(low.contains("AA normal text (4.5:1): FAIL"))
    }

    // MARK: px-to-rem family

    func testPxTools() async throws {
        XCTAssertEqual(try text("px-to-rem", options: ["value": .number(24), "root": .number(16)]),
                       "24px = 1.5000rem\n24px = 1.5000rem at 16px root\n1rem = 16px")
        let clampOut = try text("clamp-generator", options: [
            "minPx": .number(16), "maxPx": .number(36), "minVw": .number(360),
            "maxVw": .number(1200), "root": .number(16),
        ])
        XCTAssertTrue(clampOut.contains("clamp: clamp(1.0000rem, calc(0.02381 * 100vw + 0.4643rem), 2.2500rem)"), clampOut)
        let viewport = try text("viewport-calculator", options: [
            "vw": .number(50), "viewportWidth": .number(1440), "px": .number(720),
            "vh": .number(50), "viewportHeight": .number(900),
        ])
        XCTAssertTrue(viewport.contains("50vw at 1440px viewport = 720.00px"), viewport)
        XCTAssertTrue(viewport.contains("720px = 50.000vw at 1440px viewport"))
        let grid = try text("grid-calculator", options: [
            "grid": .number(8), "value": .number(30), "root": .number(16),
        ])
        XCTAssertTrue(grid.contains("30px snapped to a 8px grid = 32px"), grid)
        XCTAssertTrue(grid.contains("Nearest below: 24px"))
        XCTAssertTrue(grid.contains("Nearest above: 32px"))
        let golden = try text("golden-ratio", options: ["value": .number(1000), "base": .number(16)])
        XCTAssertTrue(golden.contains("φ = 1.618034"), golden)
        XCTAssertTrue(golden.contains("large 618.03, small 381.97"), golden)
        XCTAssertTrue(golden.contains("step 1: 25.89px"), golden)
    }

    // MARK: Subnet family

    func testSubnetCalculator() async throws {
        let out = try text("subnet-calculator", "192.168.1.10/24")
        XCTAssertTrue(out.contains("netmask: 255.255.255.0"), out)
        XCTAssertTrue(out.contains("network: 192.168.1.0/24"))
        XCTAssertTrue(out.contains("broadcast: 192.168.1.255"))
        XCTAssertTrue(out.contains("firstHost: 192.168.1.1"))
        XCTAssertTrue(out.contains("lastHost: 192.168.1.254"))
        XCTAssertTrue(out.contains("hostCount: 254"))
    }

    func testSubnetBoundaries() async throws {
        let all = try text("subnet-calculator", "0.0.0.0/0")
        XCTAssertTrue(all.contains("network: 0.0.0.0/0"), all)
        XCTAssertTrue(all.contains("broadcast: 255.255.255.255"))
        XCTAssertTrue(all.contains("hostCount: 4294967294"))
        let host = try text("subnet-calculator", "192.168.1.10/32")
        XCTAssertTrue(host.contains("firstHost: none"), host)
        XCTAssertTrue(host.contains("hostCount: 0"))
        let p31 = try text("subnet-calculator", "10.0.0.0/31")
        XCTAssertTrue(p31.contains("firstHost: none"), p31)
        XCTAssertTrue(p31.contains("hostCount: 0"))
    }

    func testCidrSplitterAndRange() async throws {
        let split = try text("cidr-splitter", "10.0.0.0/30", options: ["newPrefix": .number(32)])
        XCTAssertEqual(split, "10.0.0.0/32\n10.0.0.1/32\n10.0.0.2/32\n10.0.0.3/32")
        let blocks = try text("ip-range-to-cidr", "192.168.0.0 - 192.168.0.20")
        XCTAssertEqual(blocks, "192.168.0.0/28\n192.168.0.16/30\n192.168.0.20/32")
    }

    func testIPv6Calculator() async throws {
        let out = try text("ipv6-calculator", "2001:0db8:0000:0000:0000:ff00:0042:8329")
        XCTAssertTrue(out.contains("Expanded: 2001:0db8:0000:0000:0000:ff00:0042:8329"), out)
        XCTAssertTrue(out.contains("Compressed: 2001:db8::ff00:42:8329"), out)
        XCTAssertTrue(out.contains("Prefix: none"))
        // First longest zero run wins compression (RFC 5952).
        let tie = try text("ipv6-calculator", "2001:db8:0:0:1:0:0:1")
        XCTAssertTrue(tie.contains("Compressed: 2001:db8::1:0:0:1"), tie)
        let single = try text("ipv6-calculator", "::1/128")
        XCTAssertTrue(single.contains("Compressed: ::1"), single)
        XCTAssertTrue(single.contains("Prefix: 128"))
        await XCTAssertThrowsDevCode("ipv6-calculator", text: "2001::db8::1") { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("multiple '::' groups")
        }
    }

    func testIPConverterAndChmod() async throws {
        let dotted = try text("ip-converter", "192.168.0.1")
        XCTAssertTrue(dotted.contains("integer: 3232235521"), dotted)
        XCTAssertTrue(dotted.contains("hex: 0xc0a80001"))
        XCTAssertTrue(dotted.contains("mappedIPv6: ::ffff:c0a8:001"))
        let asInt = try text("ip-converter", "3232235521")
        XCTAssertTrue(asInt.contains("address: 192.168.0.1"))
        let chmod = try text("chmod-calculator", "755")
        XCTAssertEqual(chmod, "Octal: 0755\nSymbolic: -rwxr-xr-x\nUmask for this mode: 022")
        let chmodBits = try text("chmod-calculator", "", options: [
            "ownerRead": .bool(true), "ownerWrite": .bool(true), "ownerExecute": .bool(true),
            "groupRead": .bool(true), "groupExecute": .bool(true),
            "otherRead": .bool(true), "otherExecute": .bool(true),
        ])
        XCTAssertTrue(chmodBits.contains("Symbolic: -rwxr-xr-x"), chmodBits)
    }

    // MARK: SQL

    func testSQLFormatter() async throws {
        let out = try text("sql-formatter",
                                 "select id, name from users where age > 21 and active order by name limit 10",
                                 options: ["language": .string("sql")])
        XCTAssertEqual(out, "select\n  id,\n  name\nfrom\n  users\nwhere\n  age > 21\n  and active\norder by\n  name\nlimit\n  10")
        let insert = try text("sql-formatter", "INSERT INTO t (a,b) VALUES (1,2), (3,4)",
                                    options: ["language": .string("postgresql")])
        XCTAssertEqual(insert, "INSERT INTO\n  t (a, b)\nVALUES\n  (1, 2),\n  (3, 4)")
        let sub = try text("sql-formatter",
                                 "select * from (select id from t) x where x.id in (1,2,3)")
        XCTAssertEqual(sub, "select\n  *\nfrom\n  (\n    select\n      id\n    from\n      t\n  ) x\nwhere\n  x.id in (1, 2, 3)")
        let cse = try text("sql-formatter",
                                 "SELECT CASE WHEN a=1 THEN \"x\" ELSE \"y\" END FROM t")
        XCTAssertEqual(cse, "SELECT\n  CASE\n    WHEN a = 1 THEN \"x\"\n    ELSE \"y\"\n  END\nFROM\n  t")
        await XCTAssertThrowsDevCode("sql-formatter", text: "select 1", options: ["language": .string("postgres")]) { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("Unsupported SQL dialect: postgres")
        }
    }

    func testSQLMinifierInClauseInsert() async throws {
        XCTAssertEqual(try text("sql-minifier", "SELECT  *\nFROM   t  WHERE x = 'a  b'"),
                       "SELECT * FROM t WHERE x = 'a  b'")
        XCTAssertEqual(try text("sql-in-clause", "a, b\nc"), "IN ('a', 'b', 'c')")
        XCTAssertEqual(try text("sql-in-clause", "[\"o'clock\", 2]"), "IN ('o''clock', '2')")
        let insert = try text("sql-insert-generator",
                                    "[{\"id\":1,\"name\":\"Ada\"},{\"id\":2,\"name\":\"Bo\"}]",
                                    options: ["table": .string("users"), "dialect": .string("postgres")])
        XCTAssertEqual(insert, "INSERT INTO \"users\" (\"id\", \"name\") VALUES ('1', 'Ada');\nINSERT INTO \"users\" (\"id\", \"name\") VALUES ('2', 'Bo');")
        let csv = try text("sql-insert-generator", "id,name\n1,Ada",
                                 options: ["table": .string("users"), "dialect": .string("mysql")])
        XCTAssertEqual(csv, "INSERT INTO `users` (`id`, `name`) VALUES ('1', 'Ada');")
    }

    // MARK: HTML / CSS

    func testHTMLCSS() async throws {
        XCTAssertEqual(try text("html-formatter", "<div><p>Hello</p><p>World</p></div>"),
                       "<div>\n  <p>\n    Hello\n  </p>\n  <p>\n    World\n  </p>\n</div>")
        XCTAssertEqual(try text("html-minifier", "<div>\n  <p> Hello </p>\n</div>"),
                       "<div><p>Hello</p></div>")
        // Double space before "{" matches the web formatMarkup() output.
        XCTAssertEqual(try text("css-formatter", "a{color:red;margin:0}"),
                       "a  {\ncolor:red;\nmargin:0}")
        XCTAssertEqual(try text("css-minifier", "a {\n  color: red;\n  margin: 0;\n}\n"),
                       "a{color:red;margin:0;}")
    }

    // MARK: XML

    func testXML() async throws {
        XCTAssertEqual(try text("xml-formatter", "<root><a>1</a></root>"),
                       "<root>\n  <a>\n    1\n  </a>\n</root>")
        XCTAssertEqual(try text("xml-validator", "<root><a/></root>"), "XML is well-formed.")
        let bad = try run("xml-validator", "<a><b></a>")
        XCTAssertEqual(bad.text, "Invalid XML: Closing tag </a> does not match <b>.")
        XCTAssertEqual(bad.metadata["index"], .number(6))
        XCTAssertEqual(bad.metadata["valid"], .number(0))
        await XCTAssertThrowsDevCode("xml-formatter", text: "<a><b></a>") { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.hasPrefix("Invalid XML:")
        }
        let unclosed = try run("xml-validator", "<a>")
        XCTAssertEqual(unclosed.metadata["index"], .number(3))
    }

    // MARK: YAML

    func testYAMLFormatter() async throws {
        XCTAssertEqual(try text("yaml-formatter", "a: 1\nb:\n  - x\n  - y\n"),
                       "a: 1\nb:\n  - x\n  - y\n")
        XCTAssertEqual(try text("yaml-formatter",
                                      "a: 2024-01-01\nb: 1.0\nc: .inf\nd: yes\ne: 0o17\nf: 0xFF\ng: ~\nh: 012\n"),
                       "a: 2024-01-01\nb: 1\nc: .inf\nd: yes\ne: 15\nf: 255\ng: null\nh: 12\n")
        XCTAssertEqual(try text("yaml-formatter",
                                      "a: \"hi there\"\nb: 'it''s'\nc: plain # comment\n# top\nd: [1, 2]\n"),
                       "a: hi there\nb: it's\nc: plain\nd:\n  - 1\n  - 2\n")
        XCTAssertEqual(try text("yaml-formatter", "- name: x\n  val: true\n- name: y\n"),
                       "- name: x\n  val: true\n- name: y\n")
        XCTAssertEqual(try text("yaml-formatter", "a: |\n  line1\n  line2\nb: >\n  folded\n  text\n"),
                       "a: |\n  line1\n  line2\nb: |\n  folded text\n")
        XCTAssertEqual(try text("yaml-formatter", "a: 1\n", options: ["as": .string("json")]),
                       "{\n  \"a\": 1\n}")
    }

    func testYAMLUnsupportedAndInvalid() async throws {
        await XCTAssertThrowsDevCode("yaml-formatter", text: "a: &x 1\nb: *x\n") { error in
            guard case .unsupported = error else { return false }
            return true
        }
        await XCTAssertThrowsDevCode("yaml-formatter", text: "a: !!str 123\n") { error in
            guard case .unsupported = error else { return false }
            return true
        }
        await XCTAssertThrowsDevCode("yaml-formatter", text: "a: \"unterminated\n") { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.hasPrefix("Invalid YAML:")
        }
        await XCTAssertThrowsDevCode("yaml-formatter", text: "") { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("YAML input is empty")
        }
    }

    // MARK: Regex

    func testRegexTesterReplacement() async throws {
        let out = try run("regex-tester", "user@host", options: [
            "pattern": .string("(\\w+)@(\\w+)"),
            "flags": .string("g"),
            "replacement": .string("$2@$1"),
        ])
        XCTAssertEqual(out.text, "0: user@host")
        XCTAssertEqual(out.metadata["replaced"], .string("host@user"))
        let named = try run("regex-tester", "2024-01-15", options: [
            "pattern": .string("(?<year>\\d{4})-(?<month>\\d{2})-(?<day>\\d{2})"),
            "flags": .string("g"),
            "replacement": .string("$<day>/$<month>/$<year>"),
        ])
        XCTAssertEqual(named.metadata["replaced"], .string("15/01/2024"))
        let none = try text("regex-tester", "abc", options: [
            "pattern": .string("z+"), "flags": .string("g"),
        ])
        XCTAssertEqual(none, "No matches.")
    }

    func testRegexUnsupportedConstructs() async throws {
        await XCTAssertThrowsDevCode("regex-tester", text: "ab", options: [
            "pattern": .string("(?<=a)b"), "flags": .string("g"),
        ]) { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("lookbehind")
        }
        await XCTAssertThrowsDevCode("regex-tester", text: "ab", options: [
            "pattern": .string("a"), "flags": .string("gy"),
        ]) { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("sticky")
        }
        await XCTAssertThrowsDevCode("regex-tester", text: "ab", options: [
            "pattern": .string("\\p{NoSuchProperty}"), "flags": .string("gu"),
        ]) { error in
            guard case .invalidInput(_, let message) = error else { return false }
            return message.contains("Unicode property escape")
        }
    }

    func testRegexFamily() async throws {
        XCTAssertEqual(try text("regex-escape", "a.b*c"), "a\\.b\\*c")
        XCTAssertEqual(try text("regex-splitter", "a,b,c", options: [
            "pattern": .string(","), "flags": .string(""),
        ]), "[\n  \"a\",\n  \"b\",\n  \"c\"\n]")
        XCTAssertEqual(try text("regex-splitter", "a1b2c", options: [
            "pattern": .string("(\\d)"), "flags": .string(""),
        ]), "[\n  \"a\",\n  \"1\",\n  \"b\",\n  \"2\",\n  \"c\"\n]")
        XCTAssertEqual(try text("regex-match-extractor", "a@b.com c@d.org", options: [
            "pattern": .string("\\b\\w+@\\w+\\.\\w+\\b"), "flags": .string("g"),
        ]), "a@b.com\nc@d.org")
        XCTAssertEqual(try text("regex-match-extractor", "abc123def456", options: [
            "pattern": .string("([a-z]+)(\\d+)"), "flags": .string("g"), "group": .string("2"),
        ]), "123\n456")
        let library = try text("regex-library", options: ["query": .string("email")])
        XCTAssertTrue(library.contains("email (/"), library)
    }

    // MARK: UUID / NanoID / mock / hex

    func testUUIDAndNanoID() async throws {
        let v4 = try text("uuid-generator", options: ["howMany": .number(3), "version": .string("v4")])
        let lines = v4.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 3)
        for line in lines {
            XCTAssertTrue(line.range(of: "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$",
                                     options: .regularExpression) != nil, line)
        }
        let v7 = try text("uuid-generator", options: ["howMany": .number(2), "version": .string("v7")])
        for line in v7.split(separator: "\n") {
            XCTAssertTrue(line.range(of: "^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$",
                                     options: .regularExpression) != nil, String(line))
        }
        let nano = try text("nanoid-generator", options: [
            "howMany": .number(2), "length": .number(21),
        ])
        let nanoLines = nano.split(separator: "\n").map(String.init)
        XCTAssertEqual(nanoLines.count, 2)
        for line in nanoLines {
            XCTAssertEqual(line.count, 21)
            XCTAssertTrue(line.allSatisfy { "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".contains($0) }, line)
        }
    }

    func testMockJSON() async throws {
        let out = try text("mock-json", options: ["count": .number(3), "seed": .number(42)])
        XCTAssertTrue(out.contains("\"name\": \"Blair\""), out)
        XCTAssertTrue(out.contains("\"age\": 23"), out)
        XCTAssertTrue(out.contains("\"name\": \"Casey\""), out)
        XCTAssertTrue(out.contains("\"name\": \"Finley\""), out)
    }

    func testHexViewer() async throws {
        let out = try run("hex-viewer", files: [
            NamedBytes(name: "hello.txt", data: Data("Hello\n".utf8)),
        ])
        let body = out.text ?? ""
        XCTAssertTrue(body.hasPrefix("00000000  48 65 6c 6c 6f 0a"), body)
        XCTAssertTrue(body.contains("|Hello.|"), body)
        XCTAssertEqual(out.metadata["bytes"], .number(6))
    }

    // MARK: Code / OG images

    func testCodeToImage() async throws {
        let out = try run("code-to-image", options: [
            "code": .string("const x = 1;\nconsole.log(x);"),
            "width": .number(900), "height": .number(480),
        ])
        XCTAssertEqual(out.files.count, 1)
        let file = try XCTUnwrap(out.files.first)
        XCTAssertEqual(file.name, "code-image.png")
        XCTAssertFalse(file.data.isEmpty)
        XCTAssertEqual(out.metadata["width"], .number(900))
        XCTAssertEqual(out.metadata["height"], .number(480))
        // PNG signature + ImageIO decode with matching dimensions.
        XCTAssertEqual([UInt8](file.data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(file.data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 900)
        XCTAssertEqual(image.height, 480)
    }

    func testOGImageMaker() async throws {
        let out = try run("og-image-maker", options: [
            "title": .string("ToolKit"),
            "code": .string("Free, private browser tools."),
            "width": .number(1200), "height": .number(630),
        ])
        let file = try XCTUnwrap(out.files.first)
        XCTAssertEqual(file.name, "og-image.png")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(file.data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 1200)
        XCTAssertEqual(image.height, 630)
    }
}

// MARK: - Assertion helper

private extension XCTestCase {
    func XCTAssertThrowsDevCode(_ slug: String, text: String? = nil,
                                options: [String: OptionValue] = [:],
                                _ predicate: (EngineError) -> Bool,
                                file: StaticString = #filePath, line: UInt = #line) async {
        let engines = DeveloperCodePackage.engines()
        let engine = try? XCTUnwrap(engines[slug])
        guard let engine else {
            XCTFail("missing engine \(slug)", file: file, line: line)
            return
        }
        do {
            _ = try await engine.run(ToolInput(slug: slug, text: text,
                                               options: OptionBag(values: options)))
            XCTFail("expected throw from \(slug)", file: file, line: line)
        } catch let error as EngineError {
            XCTAssertTrue(predicate(error), "unexpected error: \(error)", file: file, line: line)
        } catch {
            XCTFail("unexpected non-EngineError: \(error)", file: file, line: line)
        }
    }
}
