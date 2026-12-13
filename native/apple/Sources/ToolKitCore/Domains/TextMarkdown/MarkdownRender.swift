import Foundation

// Hand-written CommonMark/GFM subset matching `marked` output for the
// constructs the web tools exercise: ATX/setext headings, paragraphs,
// tight/loose and nested lists, fenced/indented code, blockquotes, GFM
// tables, thematic breaks, inline emphasis/code/links/images/autolinks,
// raw HTML blocks, and task-list checkboxes.

final class MDBlockParser {
    let lines: [String]
    var pos = 0
    let progress: ProgressSink

    init(markdown: String, progress: ProgressSink) {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        lines = normalized.components(separatedBy: "\n")
        self.progress = progress
    }

    init(lines: [String], progress: ProgressSink) {
        self.lines = lines
        self.progress = progress
    }

    // MARK: line helpers

    static func indentWidth(_ line: String) -> Int {
        var width = 0
        for scalar in line.unicodeScalars {
            if scalar.value == 0x20 { width += 1 }
            else if scalar.value == 0x09 { width += 4 - (width % 4) }
            else { break }
        }
        return width
    }

    static func stripIndent(_ line: String, _ amount: Int) -> String {
        var remaining = amount
        var index = line.startIndex
        while remaining > 0, index < line.endIndex {
            let scalar = line[index].unicodeScalars.first ?? UnicodeScalar(0x20)!
            if scalar.value == 0x20 {
                remaining -= 1; index = line.index(after: index)
            } else if scalar.value == 0x09 {
                let width = 4 - ((amount - remaining) % 4)
                index = line.index(after: index)
                remaining -= width
                if remaining < 0 {
                    return String(repeating: " ", count: -remaining) + line[index...]
                }
            } else { break }
        }
        return String(line[index...])
    }

    static func isBlank(_ line: String) -> Bool {
        line.unicodeScalars.allSatisfy { $0.value == 0x20 || $0.value == 0x09 || $0.value == 0x0D }
    }

    static func trimSpaceTab(_ s: String) -> String {
        var scalars = s.unicodeScalars[...]
        while let f = scalars.first, f.value == 0x20 || f.value == 0x09 { scalars = scalars.dropFirst() }
        while let l = scalars.last, l.value == 0x20 || l.value == 0x09 { scalars = scalars.dropLast() }
        return String(scalars)
    }

    struct Fence { let char: UnicodeScalar; let count: Int; let info: String; let indent: Int }

    static func fenceInfo(_ line: String) -> Fence? {
        let indent = indentWidth(line)
        guard indent <= 3 else { return nil }
        let rest = stripIndent(line, indentWidth(line))
        guard let first = rest.unicodeScalars.first, first.value == 0x60 || first.value == 0x7E else { return nil }
        var count = 0
        for scalar in rest.unicodeScalars {
            if scalar == first { count += 1 } else { break }
        }
        guard count >= 3 else { return nil }
        let info = trimSpaceTab(String(rest.unicodeScalars.dropFirst(count)))
        if first.value == 0x60, info.contains("`") { return nil }
        return Fence(char: first, count: count, info: info, indent: indent)
    }

    static func heading(_ line: String) -> (level: Int, content: String)? {
        let indent = indentWidth(line)
        guard indent <= 3 else { return nil }
        let rest = stripIndent(line, indentWidth(line))
        var level = 0
        for scalar in rest.unicodeScalars {
            if scalar.value == 0x23 { level += 1 } else { break }
        }
        guard level >= 1, level <= 6 else { return nil }
        let after = String(rest.unicodeScalars.dropFirst(level))
        if !after.isEmpty, let f = after.unicodeScalars.first, f.value != 0x20, f.value != 0x09 {
            return nil
        }
        var content = trimSpaceTab(after)
        if content.hasSuffix("#") {
            var stripped = content
            while stripped.hasSuffix("#") { stripped.removeLast() }
            if stripped.isEmpty || stripped.last == " " || stripped.last == "\t" {
                content = trimSpaceTab(stripped)
            }
        }
        return (level, content)
    }

    static func isHR(_ line: String) -> Bool {
        guard indentWidth(line) <= 3 else { return false }
        var seen: UnicodeScalar?
        var count = 0
        for scalar in stripIndent(line, indentWidth(line)).unicodeScalars where scalar.value != 0x20 && scalar.value != 0x09 {
            if let seen {
                guard scalar == seen else { return false }
            } else { seen = scalar }
            guard scalar.value == 0x2D || scalar.value == 0x5F || scalar.value == 0x2A else { return false }
            count += 1
        }
        return count >= 3
    }

    static func setextLevel(_ line: String) -> Int? {
        let t = trimSpaceTab(line)
        guard !t.isEmpty else { return nil }
        if t.unicodeScalars.allSatisfy({ $0.value == 0x3D }) { return 1 }
        if t.unicodeScalars.allSatisfy({ $0.value == 0x2D }) { return 2 }
        return nil
    }

    static func quoteContent(_ line: String) -> String? {
        guard indentWidth(line) <= 3 else { return nil }
        let rest = stripIndent(line, indentWidth(line))
        guard rest.hasPrefix(">") else { return nil }
        var out = String(rest.dropFirst())
        if out.first == " " || out.first == "\t" { out.removeFirst() }
        return out
    }

    struct ListItemInfo {
        var indent: Int
        var ordered: Bool
        var bullet: UnicodeScalar
        var delimiter: UnicodeScalar
        var number: Int
        var content: String
        var contentIndent: Int
    }

    static func listItem(_ line: String) -> ListItemInfo? {
        let indent = indentWidth(line)
        let scalars = Array(stripIndent(line, indent).unicodeScalars)
        guard !scalars.isEmpty else { return nil }
        var ordered = false
        var number = 0
        let bullet: UnicodeScalar = scalars[0]
        var delimiter: UnicodeScalar = scalars[0]
        var markerLen = 0
        if scalars[0].value == 0x2D || scalars[0].value == 0x2B || scalars[0].value == 0x2A {
            markerLen = 1
        } else if scalars[0].value >= 0x30, scalars[0].value <= 0x39 {
            var value = 0
            var k = 0
            while k < scalars.count, scalars[k].value >= 0x30, scalars[k].value <= 0x39, k < 10 {
                value = value * 10 + Int(scalars[k].value - 0x30); k += 1
            }
            guard k <= 9, k < scalars.count, scalars[k].value == 0x2E || scalars[k].value == 0x29 else { return nil }
            ordered = true
            number = value
            delimiter = scalars[k]
            markerLen = k + 1
        } else {
            return nil
        }
        let after = scalars[markerLen...]
        if !after.isEmpty {
            let f = after.first!
            guard f.value == 0x20 || f.value == 0x09 else { return nil }
        }
        var spacesWidth = 0
        var consumed = 0
        for scalar in after {
            if scalar.value == 0x20 { spacesWidth += 1; consumed += 1 }
            else if scalar.value == 0x09 { spacesWidth += 4 - ((indent + markerLen + spacesWidth) % 4); consumed += 1 }
            else { break }
        }
        let contentIndent = indent + markerLen + (spacesWidth > 4 || spacesWidth == 0 ? 1 : spacesWidth)
        let contentScalars: [UnicodeScalar]
        if spacesWidth > 4 {
            contentScalars = Array(after.dropFirst(1))
        } else {
            contentScalars = Array(after.dropFirst(consumed))
        }
        return ListItemInfo(indent: indent, ordered: ordered, bullet: bullet,
                            delimiter: delimiter, number: number,
                            content: String(String.UnicodeScalarView(contentScalars)),
                            contentIndent: contentIndent)
    }

    static func tableCells(_ line: String) -> [String] {
        var t = trimSpaceTab(line)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|"), !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var current = ""
        var previous: Character?
        for ch in t {
            if ch == "|" && previous != "\\" {
                cells.append(trimSpaceTab(current)); current = ""
            } else {
                current.append(ch)
            }
            previous = ch
        }
        cells.append(trimSpaceTab(current))
        return cells
    }

    static func tableAligns(_ line: String) -> [Int]? {
        guard line.contains("-") else { return nil }
        let cells = tableCells(line)
        guard !cells.isEmpty else { return nil }
        var aligns: [Int] = []
        for cell in cells {
            let t = cell.filter { $0 != " " && $0 != "\t" }
            guard !t.isEmpty else { return nil }
            var starts = false, ends = false
            var body = t
            if body.hasPrefix(":") { starts = true; body.removeFirst() }
            if body.hasSuffix(":") { ends = true; body.removeLast() }
            guard !body.isEmpty, body.allSatisfy({ $0 == "-" }) else { return nil }
            aligns.append(starts && ends ? 2 : ends ? 3 : starts ? 1 : 0)
        }
        return aligns
    }

    static let blockTags: Set<String> = [
        "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption",
        "center", "col", "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "form", "frame", "frameset", "h1", "h2",
        "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend", "li",
        "link", "main", "menu", "menuitem", "nav", "noframes", "ol", "optgroup", "option",
        "p", "param", "section", "source", "summary", "table", "tbody", "td", "tfoot", "th",
        "thead", "title", "tr", "track", "ul", "script", "style", "pre", "textarea",
    ]

    static func isHTMLBlockStart(_ line: String) -> Bool {
        guard indentWidth(line) <= 3 else { return false }
        let rest = stripIndent(line, indentWidth(line))
        guard rest.hasPrefix("<") else { return false }
        if rest.hasPrefix("<!--") || rest.hasPrefix("<?") || rest.hasPrefix("<!") { return true }
        var name = ""
        var idx = rest.index(after: rest.startIndex)
        if idx < rest.endIndex, rest[idx] == "/" { idx = rest.index(after: idx) }
        while idx < rest.endIndex {
            let ch = rest[idx]
            if ch.isLetter || ch.isNumber { name.append(ch); idx = rest.index(after: idx) } else { break }
        }
        guard !name.isEmpty else { return false }
        let after = rest[idx...]
        let boundaryOK = after.isEmpty || after.first == " " || after.first == "\t" || after.first == ">" || after.hasPrefix("/>")
        return boundaryOK && blockTags.contains(name.lowercased())
    }

    // MARK: block parsing

    func parse() throws -> String {
        var out = ""
        while pos < lines.count {
            try TM.checkCancelled(progress)
            let line = lines[pos]
            if Self.isBlank(line) { pos += 1; continue }
            if let fence = Self.fenceInfo(line) {
                out += parseFence(fence); continue
            }
            if Self.indentWidth(line) >= 4 {
                out += parseIndentedCode(); continue
            }
            if let h = Self.heading(line) {
                out += "<h\(h.level)>\(MDInlineParser(h.content).parseAll())</h\(h.level)>\n"
                pos += 1; continue
            }
            if Self.isHTMLBlockStart(line) {
                out += parseHTMLBlock(); continue
            }
            if Self.isHR(line) {
                out += "<hr>\n"; pos += 1; continue
            }
            if Self.quoteContent(line) != nil {
                out += try parseBlockquote(); continue
            }
            if let item = Self.listItem(line), item.indent <= 3 {
                out += try parseList(); continue
            }
            if line.contains("|"), pos + 1 < lines.count,
               let aligns = Self.tableAligns(lines[pos + 1]),
               Self.tableCells(line).count == aligns.count {
                out += parseTable(aligns: aligns); continue
            }
            out += try parseParagraph()
        }
        return out
    }

    func parseFence(_ fence: Fence) -> String {
        pos += 1
        var content: [String] = []
        while pos < lines.count {
            let line = lines[pos]
            if let closing = Self.fenceInfo(line), closing.char == fence.char,
               closing.count >= fence.count, closing.info.isEmpty {
                pos += 1
                break
            }
            content.append(Self.stripIndent(line, fence.indent))
            pos += 1
        }
        let lang = fence.info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        let code = content.isEmpty ? "" : content.joined(separator: "\n") + "\n"
        let attr = lang.isEmpty ? "" : " class=\"language-\(TMMD.escapeAttrHref(lang))\""
        return "<pre><code\(attr)>\(TMMD.escapeHTML(code))</code></pre>\n"
    }

    func parseIndentedCode() -> String {
        var content: [String] = []
        var lastNonBlank = -1
        while pos < lines.count {
            let line = lines[pos]
            if Self.isBlank(line) {
                content.append(""); pos += 1; continue
            }
            guard Self.indentWidth(line) >= 4 else { break }
            content.append(Self.stripIndent(line, 4))
            lastNonBlank = content.count - 1
            pos += 1
        }
        if lastNonBlank >= 0 { content = Array(content[...lastNonBlank]) }
        let code = content.isEmpty ? "" : content.joined(separator: "\n") + "\n"
        return "<pre><code>\(TMMD.escapeHTML(code))</code></pre>\n"
    }

    func parseHTMLBlock() -> String {
        let first = lines[pos]
        let trimmed = Self.stripIndent(first, Self.indentWidth(first))
        var block: [String] = []
        if trimmed.hasPrefix("<!--") {
            while pos < lines.count {
                let line = lines[pos]
                block.append(line); pos += 1
                if line.contains("-->") { break }
            }
            return block.joined(separator: "\n") + "\n"
        }
        while pos < lines.count, !Self.isBlank(lines[pos]) {
            block.append(lines[pos]); pos += 1
        }
        return block.joined(separator: "\n") + "\n"
    }

    func parseBlockquote() throws -> String {
        var inner: [String] = []
        var lastWasQuoted = false
        while pos < lines.count {
            let line = lines[pos]
            if let content = Self.quoteContent(line) {
                inner.append(content); pos += 1; lastWasQuoted = true; continue
            }
            if lastWasQuoted, !Self.isBlank(line),
               Self.heading(line) == nil, Self.fenceInfo(line) == nil, !Self.isHR(line),
               Self.listItem(line) == nil || (Self.listItem(line)?.indent ?? 99) > 3 {
                inner.append(line); pos += 1; lastWasQuoted = false; continue
            }
            break
        }
        let sub = try MDBlockParser(lines: inner, progress: progress).parse()
        return "<blockquote>\n\(sub)</blockquote>\n"
    }

    func parseParagraph() throws -> String {
        func strip3(_ line: String) -> String {
            Self.stripIndent(line, min(Self.indentWidth(line), 3))
        }
        var para = [strip3(lines[pos])]
        pos += 1
        var setext: Int?
        while pos < lines.count {
            let next = lines[pos]
            if Self.isBlank(next) { break }
            if let level = Self.setextLevel(next) {
                setext = level; pos += 1; break
            }
            if Self.fenceInfo(next) != nil || Self.heading(next) != nil || Self.isHR(next)
                || Self.quoteContent(next) != nil || Self.isHTMLBlockStart(next) {
                break
            }
            if let item = Self.listItem(next), item.indent <= 3 { break }
            para.append(strip3(next)); pos += 1
        }
        var text = para.joined(separator: "\n")
        while text.last == " " || text.last == "\t" { text.removeLast() }
        let inline = MDInlineParser(text).parseAll()
        if let setext {
            return "<h\(setext)>\(inline)</h\(setext)>\n"
        }
        return "<p>\(inline)</p>\n"
    }

    func parseTable(aligns: [Int]) -> String {
        func attr(_ i: Int) -> String {
            switch aligns[i] {
            case 1: return " align=\"left\""
            case 2: return " align=\"center\""
            case 3: return " align=\"right\""
            default: return ""
            }
        }
        let header = Self.tableCells(lines[pos])
        pos += 2
        var rows: [[String]] = []
        while pos < lines.count {
            let line = lines[pos]
            if Self.isBlank(line) || Self.heading(line) != nil || Self.fenceInfo(line) != nil
                || Self.isHR(line) || Self.quoteContent(line) != nil { break }
            if let item = Self.listItem(line), item.indent <= 3 { break }
            var cells = Self.tableCells(line)
            if cells.count > aligns.count { cells = Array(cells.prefix(aligns.count)) }
            while cells.count < aligns.count { cells.append("") }
            rows.append(cells)
            pos += 1
        }
        var out = "<table>\n<thead>\n<tr>\n"
        for (i, cell) in header.enumerated() {
            out += "<th\(attr(i))>\(MDInlineParser(cell).parseAll())</th>\n"
        }
        out += "</tr>\n</thead>\n"
        if rows.isEmpty {
            out += "</table>\n"
        } else {
            out += "<tbody>"
            for row in rows {
                out += "<tr>\n"
                for (i, cell) in row.enumerated() {
                    out += "<td\(attr(i))>\(MDInlineParser(cell).parseAll())</td>\n"
                }
                out += "</tr>\n"
            }
            out += "</tbody></table>\n"
        }
        return out
    }

    func parseList() throws -> String {
        let first = Self.listItem(lines[pos])!
        let ordered = first.ordered
        let baseIndent = first.indent
        let startNumber = first.number
        func sameList(_ item: ListItemInfo) -> Bool {
            guard item.ordered == ordered else { return false }
            return ordered ? item.delimiter == first.delimiter : item.bullet == first.bullet
        }
        var items: [[String]] = []
        var cur = [first.content]
        var curContentIndent = first.contentIndent
        var loose = false
        pos += 1
        listLoop: while pos < lines.count {
            let line = lines[pos]
            if Self.isBlank(line) {
                var j = pos
                while j < lines.count && Self.isBlank(lines[j]) { j += 1 }
                if j >= lines.count { pos = j; break }
                let next = lines[j]
                if let item = Self.listItem(next), sameList(item), item.indent < curContentIndent {
                    loose = true
                    items.append(cur)
                    cur = [item.content]
                    curContentIndent = item.contentIndent
                    pos = j + 1
                    continue listLoop
                }
                if Self.indentWidth(next) > baseIndent {
                    loose = true
                    for _ in pos..<j { cur.append("") }
                    pos = j
                    continue listLoop
                }
                break listLoop
            }
            if let item = Self.listItem(line), sameList(item),
               item.indent < curContentIndent, item.indent >= baseIndent {
                items.append(cur)
                cur = [item.content]
                curContentIndent = item.contentIndent
                pos += 1
                continue listLoop
            }
            if Self.indentWidth(line) > baseIndent {
                cur.append(Self.stripIndent(line, curContentIndent))
                pos += 1
                continue listLoop
            }
            if Self.heading(line) != nil || Self.fenceInfo(line) != nil || Self.isHR(line)
                || Self.quoteContent(line) != nil { break listLoop }
            cur.append(Self.stripIndent(line, Self.indentWidth(line)))
            pos += 1
        }
        items.append(cur)

        var body = ""
        for itemLinesRaw in items {
            var itemLines = itemLinesRaw
            var checkbox = ""
            if let firstLine = itemLines.first {
                let t = Self.stripIndent(firstLine, Self.indentWidth(firstLine))
                if t.hasPrefix("[ ] ") {
                    checkbox = "<input disabled=\"\" type=\"checkbox\"> "
                    itemLines[0] = String(t.dropFirst(4))
                } else if t.hasPrefix("[x] ") || t.hasPrefix("[X] ") {
                    checkbox = "<input checked=\"\" disabled=\"\" type=\"checkbox\"> "
                    itemLines[0] = String(t.dropFirst(4))
                }
            }
            let sub = try MDBlockParser(lines: itemLines, progress: progress).parse()
            if loose {
                var content = sub
                if !checkbox.isEmpty {
                    if content.hasPrefix("<p>") {
                        content = "<p>" + checkbox + String(content.dropFirst(3))
                    } else {
                        content = checkbox + content
                    }
                }
                body += "<li>\(content)</li>\n"
            } else {
                var content = sub.replacingOccurrences(of: "<p>", with: "")
                    .replacingOccurrences(of: "</p>", with: "")
                if !checkbox.isEmpty { content = checkbox + content }
                let hasBlock = content.contains("<ul>") || content.contains("<ol>")
                    || content.contains("<pre>") || content.contains("<blockquote>")
                    || content.contains("<table>") || content.contains("<h1>")
                    || content.contains("<h2>") || content.contains("<h3>")
                    || content.contains("<h4>") || content.contains("<h5>") || content.contains("<h6>")
                if !hasBlock, content.hasSuffix("\n") { content.removeLast() }
                body += "<li>\(content)</li>\n"
            }
        }
        if ordered {
            let open = startNumber == 1 ? "<ol>\n" : "<ol start=\"\(startNumber)\">\n"
            return open + body + "</ol>\n"
        }
        return "<ul>\n" + body + "</ul>\n"
    }
}
