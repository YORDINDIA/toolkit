import Foundation

// MARK: - SQL formatter (own tokenizer, mirrors sql-formatter standard output)

enum DcSQLTokenKind {
    case word, quoted, string, number, symbol, operator_, comment
}

struct DcSQLToken {
    var kind: DcSQLTokenKind
    var text: String
    var upper: String { text.uppercased() }
}

func dcSQLTokenize(_ sql: String) -> [DcSQLToken] {
    var tokens: [DcSQLToken] = []
    let chars = Array(sql)
    var i = 0
    func isWordStart(_ c: Character) -> Bool {
        (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || c == "_" || c == "@" || c == "#"
    }
    func isWordChar(_ c: Character) -> Bool {
        isWordStart(c) || (c >= "0" && c <= "9") || c == "$"
    }
    while i < chars.count {
        let c = chars[i]
        if c.isWhitespace { i += 1; continue }
        if c == "-" && i + 1 < chars.count && chars[i + 1] == "-" {
            var s = ""
            while i < chars.count && chars[i] != "\n" { s.append(chars[i]); i += 1 }
            tokens.append(DcSQLToken(kind: .comment, text: s))
            continue
        }
        if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
            var s = "/*"
            i += 2
            while i < chars.count && !(chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "/") {
                s.append(chars[i]); i += 1
            }
            if i < chars.count { s += "*/"; i += 2 }
            tokens.append(DcSQLToken(kind: .comment, text: s))
            continue
        }
        if c == "'" {
            var s = "'"
            i += 1
            while i < chars.count {
                s.append(chars[i])
                if chars[i] == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" { s.append(chars[i + 1]); i += 2; continue }
                    i += 1; break
                }
                i += 1
            }
            tokens.append(DcSQLToken(kind: .string, text: s))
            continue
        }
        if c == "\"" || c == "`" {
            let close = c
            var s = String(c)
            i += 1
            while i < chars.count {
                s.append(chars[i])
                if chars[i] == close {
                    if i + 1 < chars.count && chars[i + 1] == close { s.append(chars[i + 1]); i += 2; continue }
                    i += 1; break
                }
                i += 1
            }
            tokens.append(DcSQLToken(kind: .quoted, text: s))
            continue
        }
        if c == "[" {
            var s = "["
            i += 1
            while i < chars.count && chars[i] != "]" { s.append(chars[i]); i += 1 }
            if i < chars.count { s.append("]"); i += 1 }
            tokens.append(DcSQLToken(kind: .quoted, text: s))
            continue
        }
        if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
            var s = ""
            while i < chars.count && (chars[i].isNumber || chars[i] == "." || chars[i] == "e" || chars[i] == "E"
                   || ((chars[i] == "+" || chars[i] == "-") && (chars[i - 1] == "e" || chars[i - 1] == "E"))) {
                s.append(chars[i]); i += 1
            }
            tokens.append(DcSQLToken(kind: .number, text: s))
            continue
        }
        if isWordStart(c) {
            var s = ""
            while i < chars.count && isWordChar(chars[i]) { s.append(chars[i]); i += 1 }
            tokens.append(DcSQLToken(kind: .word, text: s))
            continue
        }
        if c == "(" || c == ")" || c == "," || c == ";" || c == "." {
            tokens.append(DcSQLToken(kind: .symbol, text: String(c)))
            i += 1
            continue
        }
        // Operators (multi-char first).
        let two = i + 1 < chars.count ? String([c, chars[i + 1]]) : ""
        if [">=", "<=", "!=", "<>", "||", "::", ":="].contains(two) {
            tokens.append(DcSQLToken(kind: .operator_, text: two))
            i += 2
            continue
        }
        tokens.append(DcSQLToken(kind: .operator_, text: String(c)))
        i += 1
    }
    return tokens
}

func dcSQLFormatText(_ sql: String, language: String) -> String {
    let clauseWords: Set<String> = ["SELECT", "FROM", "WHERE", "HAVING", "LIMIT", "OFFSET",
                                    "VALUES", "SET", "RETURNING", "WINDOW", "EXCEPT", "INTERSECT"]
    // Two-word clause starts, keyed by first word with required second word.
    let pairStarts: [String: String] = ["GROUP": "BY", "ORDER": "BY", "INSERT": "INTO",
                                        "UNION": "ALL", "UNION ": "DISTINCT"]

    var tokens = dcSQLTokenize(sql)
    // Merge two-word clauses into single tokens (preserving original text/case).
    var merged: [DcSQLToken] = []
    var idx = 0
    while idx < tokens.count {
        let t = tokens[idx]
        if t.kind == .word, idx + 1 < tokens.count, tokens[idx + 1].kind == .word {
            let next = tokens[idx + 1].upper
            if pairStarts[t.upper] == next || (t.upper == "UNION" && next == "DISTINCT") {
                merged.append(DcSQLToken(kind: .word, text: t.text + " " + tokens[idx + 1].text))
                idx += 2
                continue
            }
            // JOIN preceded by LEFT/RIGHT/INNER/FULL/CROSS forms one clause.
            if next == "JOIN" && ["LEFT", "RIGHT", "INNER", "FULL", "CROSS", "OUTER"].contains(t.upper) {
                // LEFT [OUTER] JOIN: include optional OUTER.
                if idx + 2 < tokens.count && tokens[idx + 2].kind == .word && tokens[idx + 2].upper == "OUTER"
                    && idx + 3 < tokens.count && tokens[idx + 3].upper == "JOIN" {
                    merged.append(DcSQLToken(
                        kind: .word,
                        text: (t.text + " " + tokens[idx + 2].text + " " + tokens[idx + 3].text)))
                    idx += 4
                    continue
                }
                merged.append(DcSQLToken(kind: .word, text: t.text + " " + tokens[idx + 1].text))
                idx += 2
                continue
            }
            if t.upper == "OUTER" && next == "JOIN" {
                merged.append(DcSQLToken(kind: .word, text: t.text + " " + tokens[idx + 1].text))
                idx += 2
                continue
            }
        }
        merged.append(t)
        idx += 1
    }
    tokens = merged

    func isClauseWord(_ t: DcSQLToken) -> Bool {
        guard t.kind == .word else { return false }
        let u = t.upper
        if clauseWords.contains(u) { return true }
        if u.hasSuffix(" JOIN") || u == "JOIN" { return true }
        if u == "UNION" || u == "UNION ALL" || u == "UNION DISTINCT" { return true }
        if u == "GROUP BY" || u == "ORDER BY" || u == "INSERT INTO" { return true }
        return false
    }
    func isJoin(_ t: DcSQLToken) -> Bool {
        t.kind == .word && (t.upper.hasSuffix("JOIN"))
    }

    var lines: [String] = []
    var current = ""
    var currentIsClauseOnly = false
    var parenStack: [Bool] = [] // true = block (subquery), false = inline
    var caseDepth = 0

    func structuralDepth() -> Int { parenStack.filter { $0 }.count + caseDepth }
    /// Clause-keyword line level: block parens add their own level plus one
    /// for the content line the "(" sits on.
    func clauseIndent() -> Int {
        let blocks = parenStack.filter { $0 }.count
        return blocks + (blocks > 0 ? 1 : 0) + caseDepth
    }
    func contentIndent() -> Int { clauseIndent() + 1 }
    func indentStr(_ n: Int) -> String { String(repeating: "  ", count: Swift.max(0, n)) }
    func flush() {
        let trimmed = current.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { lines.append(current) }
        current = ""
        currentIsClauseOnly = false
    }
    func startLine(_ indent: Int) {
        flush()
        current = indentStr(indent)
    }
    func appendToken(_ t: DcSQLToken, spaceBefore: Bool) {
        if !current.trimmingCharacters(in: .whitespaces).isEmpty && spaceBefore {
            current += " "
        }
        current += t.text
    }

    var prev: DcSQLToken? = nil
    var expectInsertTable = false
    var insertTable: String? = nil
    for (ti, token) in tokens.enumerated() {
        var spaceBefore = true
        if let p = prev {
            if p.text == "(" || p.text == "." { spaceBefore = false }
            if p.kind == .operator_ && p.text == "::" { spaceBefore = false }
            // Unary minus/plus directly before a number.
            if (p.text == "-" || p.text == "+") && token.kind == .number { spaceBefore = false }
        }
        if token.text == ")" || token.text == "," || token.text == ";" || token.text == "." {
            spaceBefore = false
        }
        if token.text == "(" {
            // Function call: no space after a plain word (not a keyword),
            // except the column list after an INSERT INTO table name.
            if let p = prev, p.kind == .word, !clauseWords.contains(p.upper),
               !isClauseWord(p), p.upper != "IN", p.upper != "VALUES", p.upper != "CASE" {
                spaceBefore = false
            }
            if let p = prev, p.text == ")" || p.text == "." { spaceBefore = false }
            if let p = prev, p.kind == .word, insertTable == p.text {
                spaceBefore = true
                insertTable = nil
            }
        }
        if token.kind == .operator_ && token.text == "::" { spaceBefore = false }

        // Clause starts begin a new line at clause depth.
        if isClauseWord(token) {
            startLine(clauseIndent())
            current += token.text
            currentIsClauseOnly = true
            expectInsertTable = token.upper == "INSERT INTO"
            insertTable = nil
            prev = token
            continue
        }
        // CASE / WHEN / ELSE / END handling.
        if token.kind == .word && token.upper == "CASE" {
            if currentIsClauseOnly {
                flush()
                current = indentStr(contentIndent())
            } else if current.isEmpty {
                current = indentStr(contentIndent())
            }
            appendToken(token, spaceBefore: spaceBefore)
            caseDepth += 1
            prev = token
            continue
        }
        if token.kind == .word && (token.upper == "WHEN" || token.upper == "ELSE") && caseDepth > 0 {
            startLine(clauseIndent() + 1)
            current += token.text
            prev = token
            continue
        }
        if token.kind == .word && token.upper == "END" && caseDepth > 0 {
            caseDepth -= 1
            startLine(clauseIndent() + 1)
            current += token.text
            prev = token
            continue
        }
        // AND / OR continuation lines.
        if token.kind == .word && (token.upper == "AND" || token.upper == "OR") {
            startLine(contentIndent())
            current += token.text
            prev = token
            continue
        }
        if token.kind == .comment {
            if current.isEmpty {
                current = indentStr(contentIndent())
            }
            appendToken(token, spaceBefore: true)
            flush()
            prev = token
            continue
        }
        // Content after a bare clause line goes on the next indented line.
        // An indent-only `current` (set after a comma) keeps its indent.
        if currentIsClauseOnly {
            startLine(contentIndent())
        } else if current.isEmpty {
            current = indentStr(clauseIndent())
        }

        switch token.text {
        case "(":
            let nextTok = ti + 1 < tokens.count ? tokens[ti + 1] : nil
            let isBlock = nextTok?.kind == .word && (nextTok!.upper == "SELECT" || nextTok!.upper == "WITH" || nextTok!.text == "(")
            appendToken(token, spaceBefore: spaceBefore)
            parenStack.append(isBlock)
            if isBlock {
                flush()
            }
        case ")":
            let wasBlock = parenStack.last ?? false
            if !parenStack.isEmpty { parenStack.removeLast() }
            if wasBlock {
                startLine(contentIndent())
                current += ")"
            } else {
                appendToken(token, spaceBefore: false)
            }
        case ",":
            current += ","
            let inline = !(parenStack.last ?? false) && parenStack.allSatisfy { !$0 }
            if inline && !parenStack.isEmpty {
                // Inside inline/function parens: stay on the line.
            } else if structuralDepth() > 0 && parenStack.contains(true) && !(parenStack.last ?? false) {
                // Comma inside an inline paren within a block paren stays inline.
            } else {
                flush()
                current = indentStr(contentIndent())
            }
            _ = isJoin
        case ";":
            current += ";"
            flush()
            if ti + 1 < tokens.count { lines.append("") }
        default:
            appendToken(token, spaceBefore: spaceBefore)
            if expectInsertTable && token.kind == .word {
                insertTable = token.text
                expectInsertTable = false
            }
        }
        prev = token
    }
    flush()
    _ = language
    return lines.joined(separator: "\n")
}

func dcSQLFormat(_ input: ToolInput) async throws -> ToolOutput {
    let sql = try dcRequiredText(input)
    let language = dcOptStr(input, "language", "sql")
    let supported: Set<String> = ["sql", "standard", "mysql", "mariadb", "postgresql", "sqlite",
                                  "bigquery", "spark", "db2", "hive", "plsql", "tsql", "n1ql", "redshift",
                                  "trino", "duckdb", "flink", "clickhouse", "snowflake", "singlestoredb",
                                  "sqlite"]
    guard supported.contains(language.lowercased()) else {
        throw dcInvalid(input.slug, "SQL formatting failed: Unsupported SQL dialect: \(language)")
    }
    let formatted = dcSQLFormatText(sql, language: language)
    return dcTextOutput(formatted, kind: .code)
}
