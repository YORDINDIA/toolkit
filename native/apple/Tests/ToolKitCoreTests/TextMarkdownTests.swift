import Foundation
import XCTest
@testable import ToolKitCore

final class TextMarkdownTests: XCTestCase {
    var specs: [String: ToolSpec] = [:]
    var engines: [String: any ToolEngine] = [:]

    override func setUpWithError() throws {
        let catalog = try CatalogLoader.load()
        specs = Dictionary(uniqueKeysWithValues: catalog.tools.map { ($0.id, $0) })
        engines = TextMarkdownPackage.engines()
    }

    func run(slug: String, text: String?, extra: [(String, OptionValue)] = []) async throws -> ToolOutput {
        let spec = try XCTUnwrap(specs[slug])
        var userValues: [String: OptionValue] = [:]
        for (key, value) in extra { userValues[key] = value }
        let engine = try XCTUnwrap(engines[slug])
        return try await engine.run(ToolInput(slug: slug, text: text,
                                              options: spec.optionBag(userValues: userValues)))
    }

    func testFactoryCoversAll50Slugs() {
        XCTAssertEqual(engines.count, 50)
    }

    struct GoldenRow {
        let slug: String
        let input: String
        let extra: [(String, OptionValue)]
        let expected: String?
        let error: String?
    }

    static let goldens: [GoldenRow] = [
        GoldenRow(slug: "case-converter", input: "hello world-fooBar", extra: [("target", .string("slug"))], expected: "hello-world-foo-bar", error: nil),
        GoldenRow(slug: "case-converter", input: "hello_world foo", extra: [("target", .string("camel"))], expected: "helloWorldFoo", error: nil),
        GoldenRow(slug: "case-converter", input: "hello world", extra: [("target", .string("title"))], expected: "Hello World", error: nil),
        GoldenRow(slug: "case-converter", input: "AbC dEf", extra: [("target", .string("lower"))], expected: "abc def", error: nil),
        GoldenRow(slug: "case-converter", input: "hello world", extra: [("target", .string("bogus"))], expected: nil, error: "Unknown case style \"bogus\"."),
        GoldenRow(slug: "word-counter", input: "One two two 123 abc123", extra: [], expected: "Words: 4\nUnique words: 3", error: nil),
        GoldenRow(slug: "word-counter", input: "one two", extra: [("focus", .string("all"))], expected: "{\n  \"characters\": 7,\n  \"charactersNoSpaces\": 6,\n  \"bytes\": 7,\n  \"words\": 2,\n  \"uniqueWords\": 2,\n  \"sentences\": 1,\n  \"paragraphs\": 1,\n  \"lines\": 1,\n  \"blankLines\": 0,\n  \"readingMinutes\": 0.01,\n  \"speakingMinutes\": 0.02,\n  \"averageWordLength\": 3\n}", error: nil),
        GoldenRow(slug: "character-counter", input: "h\u{E9}llo w\u{F6}rld\n", extra: [], expected: "Characters: 12\nWithout spaces: 10\nBytes: 14", error: nil),
        GoldenRow(slug: "line-counter", input: "a\n\nccc\nb", extra: [], expected: "Lines: 4\nNon-blank: 3\nBlank: 1\nLongest line: 3 characters (line 3)", error: nil),
        GoldenRow(slug: "reading-time", input: "one two three four five", extra: [], expected: "Reading: 0.03 min\nSpeaking: 0.04 min", error: nil),
        GoldenRow(slug: "sentence-counter", input: "One two. Three four five! Six?", extra: [], expected: "Sentences: 3\nAverage words per sentence: 2", error: nil),
        GoldenRow(slug: "paragraph-counter", input: "One two.\n\nThree four five six.", extra: [], expected: "Paragraphs: 2\nParagraph 1: 2 words, 8 characters\nParagraph 2: 4 words, 20 characters", error: nil),
        GoldenRow(slug: "duplicate-word-finder", input: "the cat the dog the the", extra: [], expected: "Repeated words\nthe: 4\n\nImmediate doubles\nthe", error: nil),
        GoldenRow(slug: "duplicate-word-finder", input: "Dog dog DOG cat", extra: [], expected: "Repeated words\ndog: 3\n\nImmediate doubles\ndog", error: nil),
        GoldenRow(slug: "repeated-phrase-finder", input: "a b c a b c a b x", extra: [], expected: "a b c: 2\nb c a: 2\nc a b: 2", error: nil),
        GoldenRow(slug: "repeated-phrase-finder", input: "no repeats here at all", extra: [], expected: "No repeated phrases.", error: nil),
        GoldenRow(slug: "text-analyzer", input: "Hello world. Second sentence here!\n\nNew para words.", extra: [], expected: "{\n  \"characters\": 51,\n  \"charactersNoSpaces\": 43,\n  \"bytes\": 51,\n  \"words\": 8,\n  \"uniqueWords\": 8,\n  \"sentences\": 3,\n  \"paragraphs\": 2,\n  \"lines\": 3,\n  \"blankLines\": 1,\n  \"readingMinutes\": 0.04,\n  \"speakingMinutes\": 0.06,\n  \"averageWordLength\": 5\n}", error: nil),
        GoldenRow(slug: "text-analyzer", input: "one two two", extra: [("focus", .string("words"))], expected: "Words: 3\nUnique words: 2", error: nil),
        GoldenRow(slug: "text-analyzer", input: "one two three", extra: [("focus", .string("reading"))], expected: "Reading: 0.02 min\nSpeaking: 0.02 min", error: nil),
        GoldenRow(slug: "remove-empty-lines", input: "a\n\n \nb\n\n", extra: [], expected: "a\nb", error: nil),
        GoldenRow(slug: "remove-duplicate-lines", input: "a\nb\na\nb\nc", extra: [], expected: "a\nb\nc", error: nil),
        GoldenRow(slug: "remove-duplicate-lines", input: "A\na\nB", extra: [("ignoreCase", .bool(true))], expected: "A\nB", error: nil),
        GoldenRow(slug: "remove-duplicate-lines", input: "a\nb\na", extra: [("keepLast", .bool(true))], expected: "a\nb", error: nil),
        GoldenRow(slug: "sort-lines", input: "banana\nApple\ncherry", extra: [], expected: "Apple\nbanana\ncherry", error: nil),
        GoldenRow(slug: "sort-lines", input: "banana\nApple\ncherry", extra: [("descending", .bool(true))], expected: "cherry\nbanana\nApple", error: nil),
        GoldenRow(slug: "sort-lines", input: "ccc\na\nbb", extra: [("mode", .string("length"))], expected: "a\nbb\nccc", error: nil),
        GoldenRow(slug: "sort-lines", input: "a10\na2\na1", extra: [("mode", .string("natural"))], expected: "a1\na2\na10", error: nil),
        GoldenRow(slug: "reverse-lines", input: "a\nb\nc", extra: [], expected: "c\nb\na", error: nil),
        GoldenRow(slug: "shuffle-lines", input: "a\nb\nc\nd\ne", extra: [("seed", .number(42))], expected: "c\nd\ne\na\nb", error: nil),
        GoldenRow(slug: "trim-whitespace", input: "  a  \n\t b\t ", extra: [], expected: "a\nb", error: nil),
        GoldenRow(slug: "trim-whitespace", input: "  a   b  \n c  d ", extra: [("all", .bool(true))], expected: "a b\nc d", error: nil),
        GoldenRow(slug: "remove-extra-spaces", input: "a   b\t\tc  \n  d   e  ", extra: [], expected: "a b c\nd e", error: nil),
        GoldenRow(slug: "line-numbers", input: "a\nb\ncc", extra: [], expected: "1\na\n2\nb\n3\ncc", error: nil),
        GoldenRow(slug: "line-numbers", input: "1: a\n2) b\n10 - c", extra: [("mode", .string("remove"))], expected: "a\nb\nc", error: nil),
        GoldenRow(slug: "line-numbers", input: "a\nb", extra: [("start", .number(9)), ("separator", .string(". ")), ("pad", .bool(false))], expected: "9. a\n10. b", error: nil),
        GoldenRow(slug: "text-cleaner", input: "  Hello   World  \n\nhello\tworld\nHello   World", extra: [], expected: "Hello World\nhello world\nHello World", error: nil),
        GoldenRow(slug: "text-cleaner", input: "b\nA\nb\na", extra: [("dedupe", .bool(true))], expected: "b\nA\na", error: nil),
        GoldenRow(slug: "text-cleaner", input: "banana\nApple\ncherry", extra: [("sort", .string("alphabetical"))], expected: "Apple\nbanana\ncherry", error: nil),
        GoldenRow(slug: "extract-emails", input: "a@b.com x.y+z@sub.dom-ain.org dup a@b.com @nope", extra: [], expected: "a@b.com\nx.y+z@sub.dom-ain.org", error: nil),
        GoldenRow(slug: "extract-urls", input: "see https://ex.com/path?a=1. and www.foo.bar/x, (https://in.paren.com)", extra: [], expected: "https://ex.com/path?a=1\nwww.foo.bar/x\nhttps://in.paren.com", error: nil),
        GoldenRow(slug: "extract-hashtags", input: "#Hello #world_2 #123 not#tag?", extra: [], expected: "#Hello\n#world_2\n#123\n#tag", error: nil),
        GoldenRow(slug: "extract-mentions", input: "hi @bob and @alice_2 mail a@b.com", extra: [], expected: "@bob\n@alice_2\n@b", error: nil),
        GoldenRow(slug: "extract-numbers", input: "price 3.14 and -42 and 1e5 and 007", extra: [], expected: "3.14\n-42\n1e5\n007", error: nil),
        GoldenRow(slug: "extract-phone-numbers", input: "call +1 555-123-4567 or (415) 555 0132 end", extra: [], expected: "+1 555-123-4567\n(415) 555 0132", error: nil),
        GoldenRow(slug: "find-replace", input: "hello world hello", extra: [("search", .string("hello")), ("replace", .string("hi"))], expected: "hi world hi", error: nil),
        GoldenRow(slug: "find-replace", input: "abc123def456", extra: [("search", .string("([0-9]+)")), ("replace", .string("<$1>")), ("regex", .bool(true))], expected: "abc<123>def<456>", error: nil),
        GoldenRow(slug: "find-replace", input: "a1 b2", extra: [("search", .string("[0-9]")), ("replace", .string("[$&]")), ("regex", .bool(true))], expected: "a[1] b[2]", error: nil),
        GoldenRow(slug: "find-replace", input: "aaa", extra: [("search", .string("a")), ("replace", .string("b")), ("regex", .bool(true)), ("flags", .string(""))], expected: "baa", error: nil),
        GoldenRow(slug: "find-replace", input: "Hello HELLO", extra: [("search", .string("hello")), ("replace", .string("x")), ("regex", .bool(true)), ("flags", .string("gi"))], expected: "x x", error: nil),
        GoldenRow(slug: "find-replace", input: "hello", extra: [("search", .string("([")), ("replace", .string("x")), ("regex", .bool(true))], expected: nil, error: "Invalid search pattern: Invalid regular expression: /([/g: Unterminated character class"),
        GoldenRow(slug: "find-replace", input: "hello", extra: [("search", .string("")), ("replace", .string("x"))], expected: nil, error: "A non-empty 'search' option is required."),
        GoldenRow(slug: "lorem-ipsum", input: "", extra: [("unit", .string("words")), ("count", .number(5)), ("seed", .number(42))], expected: "et consectetur irure labore quis", error: nil),
        GoldenRow(slug: "lorem-ipsum", input: "", extra: [("unit", .string("sentences")), ("count", .number(2)), ("seed", .number(7))], expected: "Dreprehenderit mollit sit sunt veniam sit amet. Econsequat nisi duis reprehenderit sint occaecat ullamco aliquip sunt veniam ex consectetur excepteur proident.", error: nil),
        GoldenRow(slug: "lorem-ipsum", input: "", extra: [("unit", .string("paragraphs")), ("count", .number(2)), ("seed", .number(99))], expected: "Rad veniam velit ipsum minim culpa dolore. Cad elit reprehenderit esse culpa non anim laboris anim dolore excepteur minim. Lenim duis voluptate et commodo quis pariatur exercitation ad est exercitation. Mamet pariatur do laborum deserunt culpa amet exercitation qui occaecat.\n\nMofficia proident commodo ad est quis. Vut eiusmod adipiscing proident reprehenderit laboris labore. Cduis irure culpa incididunt eiusmod nulla id lorem id cillum. Aad culpa eu reprehenderit cupidatat aliquip consequat labore commodo elit dolore in nostrud. Squis labore nisi proident excepteur est et ut in exercitation mollit.", error: nil),
        GoldenRow(slug: "lorem-ipsum", input: "", extra: [("unit", .string("bogus")), ("count", .number(1)), ("seed", .number(42))], expected: "Ilabore quis ipsum nisi elit. Lsunt ea velit culpa in consectetur sed anim mollit officia duis tempor duis. Anon do proident aliquip sit ipsum consequat. Scillum quis irure eu fugiat nulla laborum nisi adipiscing incididunt nisi sed sint.", error: nil),
        GoldenRow(slug: "markdown-editor", input: "# Title\n\nPara **bold** *it* `code` ~~del~~ [link](https://e.com \"T\") ![a](i.png).\n\n- one\n- two\n\n1. first\n2. second\n\n```js\nlet x = 1 < 2;\n```\n\n| a | b |\n|---|--:|\n| 1 | 2 |\n\n> quoted\n\n---\n", extra: [], expected: "<h1>Title</h1>\n<p>Para <strong>bold</strong> <em>it</em> <code>code</code> <del>del</del> <a href=\"https://e.com\" title=\"T\">link</a> <img src=\"i.png\" alt=\"a\">.</p>\n<ul>\n<li>one</li>\n<li>two</li>\n</ul>\n<ol>\n<li>first</li>\n<li>second</li>\n</ol>\n<pre><code class=\"language-js\">let x = 1 &lt; 2;\n</code></pre>\n<table>\n<thead>\n<tr>\n<th>a</th>\n<th align=\"right\">b</th>\n</tr>\n</thead>\n<tbody><tr>\n<td>1</td>\n<td align=\"right\">2</td>\n</tr>\n</tbody></table>\n<blockquote>\n<p>quoted</p>\n</blockquote>\n<hr>\n", error: nil),
        GoldenRow(slug: "markdown-preview", input: "# Hi\n\ntext **b**\n", extra: [], expected: "<h1>Hi</h1>\n<p>text <strong>b</strong></p>\n", error: nil),
        GoldenRow(slug: "markdown-to-html", input: "## Sub\n\n- x\n- y\n", extra: [], expected: "<h2>Sub</h2>\n<ul>\n<li>x</li>\n<li>y</li>\n</ul>\n", error: nil),
        GoldenRow(slug: "text-diff", input: "a\nb\nc", extra: [("second", .string("a\nx\nc\nd"))], expected: "  a\n- b\n+ x\n  c\n+ d", error: nil),
        GoldenRow(slug: "text-diff", input: "a\nb\nc", extra: [("second", .string("a\nx\nc\nd")), ("context", .number(0))], expected: "  a\n- b\n+ x\n  c\n+ d", error: nil),
        GoldenRow(slug: "text-diff", input: "a\nb\nc", extra: [], expected: nil, error: "A second text is required. Supply it as the 'second' option or a handoff."),
        GoldenRow(slug: "markdown-diff", input: "# A\nold\n", extra: [("second", .string("# A\nnew\n"))], expected: "  # A\n- old\n+ new\n  ", error: nil),
        GoldenRow(slug: "markdown-toc", input: "# Title\n\n## Sub One!\n\ntext\n\n## Sub One\n\n```\n# Not Heading\n```\n\n### Deep-er Heading\n", extra: [], expected: "- [Title](#title)\n  - [Sub One!](#sub-one)\n  - [Sub One](#sub-one-1)\n    - [Deep-er Heading](#deep-er-heading)", error: nil),
        GoldenRow(slug: "markdown-link-extractor", input: "[a](https://a.com) ![img](i.png) [b](https://b.com \"t\")\n\n[ref]: https://r.com\n\n<https://auto.com>\n", extra: [], expected: "[\n  {\n    \"kind\": \"link\",\n    \"label\": \"a\",\n    \"url\": \"https://a.com\"\n  },\n  {\n    \"kind\": \"image\",\n    \"label\": \"img\",\n    \"url\": \"i.png\"\n  },\n  {\n    \"kind\": \"link\",\n    \"label\": \"b\",\n    \"url\": \"https://b.com\"\n  },\n  {\n    \"kind\": \"reference\",\n    \"label\": \"ref\",\n    \"url\": \"https://r.com\"\n  },\n  {\n    \"kind\": \"autolink\",\n    \"label\": \"https://auto.com\",\n    \"url\": \"https://auto.com\"\n  }\n]", error: nil),
        GoldenRow(slug: "markdown-formatter", input: "#NoSpace\ntext   \n-item\n1.item\n\n\n\n\nafter\n", extra: [], expected: "# NoSpace\ntext\n- item\n1. item\n\n\nafter\n", error: nil),
        GoldenRow(slug: "html-to-markdown", input: "<h2>Title</h2><p>Hello <strong>bold</strong> and <em>it</em> <a href=\"https://e.com\">link</a></p><ul><li>one</li><li>two</li></ul>", extra: [], expected: "## Title\n\nHello **bold** and *it* [link](https://e.com)\n\n- one\n- two", error: nil),
        GoldenRow(slug: "strip-html-tags", input: "<p>Hello <b>World</b></p><script>alert(1)</script>\n\n\n<p>Next&nbsp;line &amp; more &#65;</p>", extra: [], expected: "Hello World\n\nNext line & more A", error: nil),
        GoldenRow(slug: "smart-quotes", input: "\u{201C}Hello\u{201D} \u{2018}world\u{2019} \u{2014} dash \u{2026} end\u{A0}nbsp", extra: [], expected: "\"Hello\" 'world' - dash ... end nbsp", error: nil),
        GoldenRow(slug: "bold-text-generator", input: "Hello World 123", extra: [], expected: "\u{1D407}\u{1D41E}\u{1D425}\u{1D425}\u{1D428} \u{1D416}\u{1D428}\u{1D42B}\u{1D425}\u{1D41D} 123", error: nil),
        GoldenRow(slug: "italic-text-generator", input: "Hello World 123", extra: [], expected: "\u{1D60F}\u{1D626}\u{1D62D}\u{1D62D}\u{1D630} \u{1D61E}\u{1D630}\u{1D633}\u{1D62D}\u{1D625} 123", error: nil),
        GoldenRow(slug: "cursive-text-generator", input: "Hello World 123", extra: [], expected: "\u{210B}\u{212F}\u{1D4C1}\u{1D4C1}\u{2134} \u{1D4B2}\u{2134}\u{1D4C7}\u{1D4C1}\u{1D4B9} 123", error: nil),
        GoldenRow(slug: "strikethrough-text", input: "Hello World 123", extra: [], expected: "H\u{336}e\u{336}l\u{336}l\u{336}o\u{336} \u{336}W\u{336}o\u{336}r\u{336}l\u{336}d\u{336} \u{336}1\u{336}2\u{336}3", error: nil),
        GoldenRow(slug: "upside-down-text", input: "Hello 123!", extra: [], expected: "\u{BF}\u{3123}\u{190}\u{1105} oll\u{1DD}H", error: nil),
        GoldenRow(slug: "small-caps-text", input: "Hello World", extra: [], expected: "\u{29C}\u{1D07}\u{29F}\u{29F}\u{1D0F} \u{1D21}\u{1D0F}\u{280}\u{29F}\u{1D05}", error: nil),
        GoldenRow(slug: "bubble-text", input: "Hello World 123", extra: [], expected: "\u{24BD}\u{24D4}\u{24DB}\u{24DB}\u{24DE} \u{24CC}\u{24DE}\u{24E1}\u{24DB}\u{24D3} 123", error: nil),
        GoldenRow(slug: "fancy-text-generator", input: "Hello World", extra: [], expected: "\u{1D407}\u{1D41E}\u{1D425}\u{1D425}\u{1D428} \u{1D416}\u{1D428}\u{1D42B}\u{1D425}\u{1D41D}", error: nil),
        GoldenRow(slug: "fancy-text-generator", input: "Hi", extra: [("all", .bool(true))], expected: "bold: \u{1D407}\u{1D422}\nitalic: \u{1D60F}\u{1D62A}\nscript: \u{210B}\u{1D4BE}\nbold-script: \u{1D4D7}\u{1D4F2}\nsans: \u{1D5A7}\u{1D5C2}\nmonospace: \u{1D677}\u{1D692}\ndouble: \u{210D}\u{1D55A}\nbubble: \u{24BD}\u{24D8}\nsquare: \u{1F177}\u{1F178}\nsmall-caps: \u{29C}\u{26A}\nupside: \u{1D09}H\nstrike: H\u{336}i", error: nil),
        GoldenRow(slug: "fancy-text-generator", input: "Hi Yo", extra: [("style", .string("italic"))], expected: "\u{1D60F}\u{1D62A} \u{1D620}\u{1D630}", error: nil),
        GoldenRow(slug: "fancy-to-plain-text", input: "\u{1D407}\u{1D41E}\u{1D425}\u{1D425}\u{1D428} \u{1D416}\u{1D428}\u{1D42B}\u{1D425}\u{1D41D} \u{210B}\u{212F}\u{1D4C1}\u{1D4C1}\u{2134} \u{1D4B2}\u{2134}\u{1D4C7}\u{1D4C1}\u{1D4B9} \u{24BD}\u{24D4}\u{24DB}\u{24DB}\u{24DE} \u{24CC}\u{24DE}\u{24E1}\u{24DB}\u{24D3}", extra: [], expected: "Hello World Hello World Hello World", error: nil),
        GoldenRow(slug: "fancy-to-plain-text", input: "\u{1D407}\u{E9}llo \u{1D416}\u{1D428}\u{1D42B}\u{1D425}\u{1D41D}", extra: [], expected: "HeOOL World", error: nil),
        GoldenRow(slug: "text-redactor", input: "Mail bob@ex.com call 555-123-4567 card 4111 1111 1111 1111 end", extra: [], expected: "Mail [REDACTED] call [REDACTED] card [REDACTED] end", error: nil),
        GoldenRow(slug: "text-redactor", input: "John Smith emailed bob@ex.com", extra: [("names", .bool(true))], expected: "John Smith emailed [REDACTED]", error: nil),
        GoldenRow(slug: "text-redactor", input: "secret codeword here and CODEWORD again", extra: [("customTerms", .string("codeword"))], expected: "secret [REDACTED] here and [REDACTED] again", error: nil),
        GoldenRow(slug: "text-redactor", input: "mail bob@ex.com", extra: [("rules", .string("card,ssn"))], expected: "mail bob@ex.com", error: nil),
        GoldenRow(slug: "text-redactor", input: "call 555-123-4567 or visit https://ex.com/x", extra: [], expected: "call [REDACTED] or visit [REDACTED]", error: nil),
        GoldenRow(slug: "text-redactor", input: "", extra: [], expected: nil, error: "Paste some text to redact."),
    ]

    func testGoldens() async throws {
        for row in Self.goldens {
            if let error = row.error {
                do {
                    _ = try await run(slug: row.slug, text: row.input, extra: row.extra)
                    XCTFail("\(row.slug): expected error \(error)")
                } catch let engineError as EngineError {
                    if error.hasPrefix("Invalid search pattern:") {
                        XCTAssertEqual(engineError.code, "malformed", row.slug)
                        XCTAssertTrue(engineError.errorDescription?.hasPrefix("Invalid search pattern:") ?? false,
                                      "\(row.slug): \(String(describing: engineError.errorDescription))")
                    } else {
                        XCTAssertEqual(engineError.errorDescription, error, row.slug)
                    }
                }
                continue
            }
            let output = try await run(slug: row.slug, text: row.input, extra: row.extra)
            XCTAssertEqual(output.text, row.expected, "\(row.slug) input=\(row.input.debugDescription)")
        }
    }

    func testGoldenCoverageIsAll50() {
        var covered = Set(Self.goldens.map(\.slug))
        covered.formUnion(["encrypt-text", "decrypt-text"])
        XCTAssertEqual(covered.count, 50)
        XCTAssertEqual(Set(engines.keys), covered)
    }

    // MARK: - encryption

    func testEncryptDecryptRoundTrip() async throws {
        let encrypted = try await run(slug: "encrypt-text", text: "  secret hello  ",
                                      extra: [("password", .string("hunter2"))])
        let encoded = try XCTUnwrap(encrypted.text)
        XCTAssertEqual(encrypted.metadata["algorithm"], .string("AES-256-GCM"))
        let decrypted = try await run(slug: "decrypt-text", text: encoded,
                                      extra: [("password", .string("hunter2"))])
        XCTAssertEqual(decrypted.text, "secret hello")
    }

    func testDecryptWebFormatVector() async throws {
        let decrypted = try await run(slug: "decrypt-text", text: "WU9SRC1FTkMtdjEKlAAAAHsidiI6MSwibmFtZSI6Im1lc3NhZ2UudHh0IiwidHlwZSI6InRleHQvcGxhaW4iLCJrZGYiOiJQQktERjItU0hBMjU2IiwiaXRlcmF0aW9ucyI6MjUwMDAwLCJzYWx0IjoiQUJFaU0wUlZabmVJbWFxN3pOM3Uvdz09IiwiaXYiOiJBUUlEQkFVR0J3Z0pDZ3NNIn0F+uoixWxno7y8JbENevWgJtGjgyoECJSplryE",
                                      extra: [("password", .string("hunter2"))])
        XCTAssertEqual(decrypted.text, "secret hello")
    }

    func testPackMatchesWebVectorAndHeader() throws {
        let vector = Data(base64Encoded: "WU9SRC1FTkMtdjEKlAAAAHsidiI6MSwibmFtZSI6Im1lc3NhZ2UudHh0IiwidHlwZSI6InRleHQvcGxhaW4iLCJrZGYiOiJQQktERjItU0hBMjU2IiwiaXRlcmF0aW9ucyI6MjUwMDAwLCJzYWx0IjoiQUJFaU0wUlZabmVJbWFxN3pOM3Uvdz09IiwiaXYiOiJBUUlEQkFVR0J3Z0pDZ3NNIn0F+uoixWxno7y8JbENevWgJtGjgyoECJSplryE")!
        let bytes = [UInt8](vector)
        XCTAssertEqual(String(decoding: bytes[0..<12], as: UTF8.self), "YORD-ENC-v1\n")
        let fixedSalt: [UInt8] = [0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
                                  0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]
        let fixedIV: [UInt8] = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C]
        let packed = try TMCEngine.webFormatCiphertext(plaintext: Array("secret hello".utf8),
                                                       password: "hunter2",
                                                       salt: fixedSalt, iv: fixedIV, slug: "decrypt-text")
        XCTAssertEqual(packed, bytes)
        let metaLength = Int(bytes[12]) | Int(bytes[13]) << 8 | Int(bytes[14]) << 16 | Int(bytes[15]) << 24
        let meta = String(decoding: bytes[16..<(16 + metaLength)], as: UTF8.self)
        XCTAssertTrue(meta.contains("\"kdf\":\"PBKDF2-SHA256\""))
        XCTAssertTrue(meta.contains("\"iterations\":250000"))
    }

    func testDecryptErrors() async throws {
        await assertEngineError(slug: "decrypt-text", text: "WU9SRC1FTkMtdjEKlAAAAHsidiI6MSwibmFtZSI6Im1lc3NhZ2UudHh0IiwidHlwZSI6InRleHQvcGxhaW4iLCJrZGYiOiJQQktERjItU0hBMjU2IiwiaXRlcmF0aW9ucyI6MjUwMDAwLCJzYWx0IjoiQUJFaU0wUlZabmVJbWFxN3pOM3Uvdz09IiwiaXYiOiJBUUlEQkFVR0J3Z0pDZ3NNIn0F+uoixWxno7y8JbENevWgJtGjgyoECJSplryE",
                                extra: [("password", .string("wrong"))],
                                code: "malformed",
                                message: "Wrong password or the encrypted file was modified.")
        let notEncrypted = Data("hello".utf8).base64EncodedString()
        await assertEngineError(slug: "decrypt-text", text: notEncrypted,
                                extra: [("password", .string("hunter2"))],
                                code: "malformed",
                                message: "This is not a Yord encrypted file.")
        await assertEngineError(slug: "decrypt-text", text: "!!!not-base64!!!",
                                extra: [("password", .string("hunter2"))],
                                code: "malformed",
                                message: "The encrypted text is not valid Base64.")
        await assertEngineError(slug: "encrypt-text", text: "hello",
                                extra: [("password", .string(""))],
                                code: "malformed", message: "Enter a password.")
        await assertEngineError(slug: "encrypt-text", text: "   ",
                                extra: [("password", .string("hunter2"))],
                                code: "malformed", message: "Enter some text.")
    }

    // MARK: - errors and limits

    func assertEngineError(slug: String, text: String?, extra: [(String, OptionValue)],
                           code: String, message: String) async {
        do {
            _ = try await run(slug: slug, text: text, extra: extra)
            XCTFail("\(slug): expected error \(message)")
        } catch let engineError as EngineError {
            XCTAssertEqual(engineError.code, code, slug)
            XCTAssertEqual(engineError.errorDescription, message, slug)
        } catch {
            XCTFail("\(slug): unexpected error \(error)")
        }
    }

    func testOversizedText() async throws {
        let big = String(repeating: "a", count: 10 * 1024 * 1024 + 1)
        do {
            _ = try await run(slug: "word-counter", text: big)
            XCTFail("expected tooLarge")
        } catch let engineError as EngineError {
            XCTAssertEqual(engineError.code, "too-large")
        }
    }

    func testMissingTextInput() async throws {
        do {
            _ = try await run(slug: "word-counter", text: nil)
            XCTFail("expected invalidInput")
        } catch let engineError as EngineError {
            XCTAssertEqual(engineError.errorDescription, "Text input is required.")
        }
    }

    func testStripHTMLTagsInvalidCodePoint() async throws {
        do {
            _ = try await run(slug: "strip-html-tags", text: "&#999999999;")
            XCTFail("expected invalidInput")
        } catch let engineError as EngineError {
            XCTAssertEqual(engineError.code, "malformed")
            XCTAssertTrue(engineError.errorDescription?.hasPrefix("Invalid code point:") ?? false)
        }
    }

    func testMarkdownSanitizesScriptAndJavascriptLinks() async throws {
        let output = try await run(slug: "markdown-editor",
                                   text: "# Hi\n\n<script>alert(1)</script>\n\n[x](javascript:alert(1))\n")
        let html = try XCTUnwrap(output.text)
        XCTAssertTrue(html.contains("<h1>Hi</h1>"))
        XCTAssertFalse(html.contains("script"))
        XCTAssertFalse(html.contains("javascript:"))
        XCTAssertTrue(html.contains("href=\"#\""))
    }

    func testSanitizeHTMLDirectly() {
        XCTAssertEqual(TMMD.sanitizeHTML("<p onclick=\"x()\">a</p><script>b</script>"), "<p>a</p>")
        XCTAssertEqual(TMMD.sanitizeHTML("<a href=\"javascript:alert(1)\">x</a>"), "<a href=\"#\">x</a>")
    }
}
