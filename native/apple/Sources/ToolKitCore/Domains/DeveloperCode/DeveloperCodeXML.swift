import Foundation

// MARK: - XML (web `xmlWellFormed` / `formatXml` semantics)

struct DcXMLCheck {
    var valid: Bool
    var error: String? = nil
    var index: Int? = nil
}

func dcXMLWellFormed(_ xml: String) -> DcXMLCheck {
    let pattern = "<!--[\\s\\S]*?-->|<\\?[\\s\\S]*?\\?>|<!\\[CDATA\\[[\\s\\S]*?\\]\\]>|</?[^>]+>"
    guard let re = try? NSRegularExpression(pattern: pattern) else {
        return DcXMLCheck(valid: true)
    }
    var stack: [String] = []
    var cursor = 0
    let nsRange = NSRange(xml.startIndex..., in: xml)
    for match in re.matches(in: xml, range: nsRange) {
        let at = match.range.location
        cursor = at + match.range.length
        _ = cursor
        guard let range = Range(match.range, in: xml) else { continue }
        let token = String(xml[range])
        if token.hasPrefix("<!--") || token.hasPrefix("<?") || token.hasPrefix("<![CDATA[") {
            continue
        }
        if token.hasPrefix("</") {
            // ^<\/([^\s>]+)
            var name = ""
            for c in token.dropFirst(2) {
                if c.isWhitespace || c == ">" { break }
                name.append(c)
            }
            let open = stack.popLast()
            if open != name {
                return DcXMLCheck(valid: false,
                                   error: "Closing tag </\(name)> does not match <\(open ?? "undefined")>.",
                                   index: at)
            }
            continue
        }
        // ^<([^\s/>]+)
        var name = ""
        for c in token.dropFirst() {
            if c.isWhitespace || c == "/" || c == ">" { break }
            name.append(c)
        }
        if !name.isEmpty && !token.hasSuffix("/>") {
            stack.append(name)
        }
    }
    if let last = stack.last {
        return DcXMLCheck(valid: false, error: "Unclosed tag <\(last)>.", index: (xml as NSString).length)
    }
    return DcXMLCheck(valid: true)
}

func dcFormatXML(_ xml: String) -> String {
    let collapsed = dcRegexReplace(">\\s*<", "><", in: xml) ?? xml
    guard let re = try? NSRegularExpression(pattern: "<[^>]+>|[^<]+") else { return xml }
    let tokens = re.matches(in: collapsed, range: NSRange(collapsed.startIndex..., in: collapsed))
        .map { String(collapsed[Range($0.range, in: collapsed)!]) }
    var result: [String] = []
    var indent = 0
    for token in tokens {
        if token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !token.hasPrefix("<") {
            continue
        }
        let isClose = token.hasPrefix("</")
        if isClose { indent = Swift.max(0, indent - 1) }
        result.append(String(repeating: "  ", count: indent)
            + token.trimmingCharacters(in: .whitespacesAndNewlines))
        // /^<[^!?/][^>]*[^/]>$/ and not CDATA
        if token.hasPrefix("<") && !token.hasPrefix("<![CDATA[") {
            let inner = token.dropFirst()
            if let f = inner.first, f != "!" && f != "?" && f != "/" {
                if token.hasSuffix(">") && !token.hasSuffix("/>") && token.count > 1 {
                    indent += 1
                }
            }
        }
    }
    return result.joined(separator: "\n")
}

func dcXMLFormat(_ input: ToolInput) async throws -> ToolOutput {
    let xml = try dcRequiredText(input)
    let check = dcXMLWellFormed(xml)
    if !check.valid {
        throw dcInvalid(input.slug, "Invalid XML: \(check.error ?? "")")
    }
    let mode = dcOptStr(input, "mode", "pretty")
    let text: String
    if mode == "minify" {
        var s = dcRegexReplace(">\\s+<", "><", in: xml) ?? xml
        s = dcRegexReplace("\\s+", " ", in: s) ?? s
        s = dcRegexReplace("> <", "><", in: s) ?? s
        text = s.trimmingCharacters(in: .whitespacesAndNewlines)
    } else {
        text = dcFormatXML(xml)
    }
    return dcTextOutput(text, kind: .code)
}

func dcXMLValidate(_ input: ToolInput) async throws -> ToolOutput {
    let xml = try dcRequiredText(input)
    let check = dcXMLWellFormed(xml)
    if !check.valid {
        var meta: [String: MetadataValue] = ["valid": .number(0)]
        if let e = check.error { meta["error"] = .string(e) }
        if let i = check.index { meta["index"] = .number(Double(i)) }
        return dcTextOutput("Invalid XML: \(check.error ?? "")", metadata: meta)
    }
    return dcTextOutput("XML is well-formed.", metadata: ["valid": .number(1)])
}
