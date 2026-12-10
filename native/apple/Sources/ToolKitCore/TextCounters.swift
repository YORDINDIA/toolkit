import Foundation

extension LocalTool {
    static func countWords(_ text: String) -> String {
        // Production /\p{L}[\p{L}\p{N}'’-]*/gu: digits may continue but not start a word.
        // In particular a combining mark separates tokens; do not apply word segmentation.
        let scalars = text.unicodeScalars
        var start: String.UnicodeScalarView.Index?, words = 0
        var unique = Set<Data>()
        let locale = Locale(identifier: "en_US_POSIX")
        func finish(at end: String.UnicodeScalarView.Index) {
            guard let begin = start else { return }
            let word = String(scalars[begin..<end])
            // JS lowercases whole strings (including contextual sigma), not one scalar at a time.
            // JS Set compares exact strings, unlike Swift which equates canonically equivalent forms.
            unique.insert(Data(word.lowercased(with: locale).utf8))
            words += 1
            start = nil
        }
        for i in scalars.indices {
            let scalar = scalars[i]
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
                if start == nil { start = i }
            case .decimalNumber, .letterNumber, .otherNumber: break
            default:
                if scalar.value != 0x27 && scalar.value != 0x2019 && scalar.value != 0x2d { finish(at: i) }
            }
        }
        finish(at: scalars.endIndex)
        return "Words: \(words)\nUnique words: \(unique.count)"
    }

    static func countCharacters(_ text: String) -> String {
        var nonSpaces = 0
        for scalar in text.unicodeScalars where !jsWhitespace.contains(scalar) {
            nonSpaces += scalar.value > 0xffff ? 2 : 1
        }
        return "Characters: \(text.utf16.count)\nWithout spaces: \(nonSpaces)\nBytes: \(text.utf8.count)"
    }

    static func processLines(_ text: String, removeEmpty: Bool) -> String {
        // JS split(/\r?\n/) preserves the final empty line and keeps lone CR in the data.
        let bytes = text.utf8
        var start = bytes.startIndex, lines = 0, nonBlank = 0, longest = 0, longestIndex = 0
        var kept = [UInt8]()
        if removeEmpty { kept.reserveCapacity(bytes.count) }
        func visit(_ end: String.UTF8View.Index, endedWithLF: Bool) {
            var row = bytes[start..<end]
            if endedWithLF && row.last == 13 { row = row.dropLast() }
            lines += 1
            let line = String(decoding: row, as: UTF8.self)
            if !removeEmpty {
                let length = line.utf16.count
                if length > longest { longest = length; longestIndex = lines }
            }
            if line.unicodeScalars.contains(where: { !jsWhitespace.contains($0) }) {
                if removeEmpty {
                    if nonBlank != 0 { kept.append(10) }
                    kept.append(contentsOf: row)
                }
                nonBlank += 1
            }
        }
        for i in bytes.indices where bytes[i] == 10 {
            visit(i, endedWithLF: true)
            start = bytes.index(after: i)
        }
        visit(bytes.endIndex, endedWithLF: false)
        return removeEmpty ? String(decoding: kept, as: UTF8.self) :
            "Lines: \(lines)\nNon-blank: \(nonBlank)\nBlank: \(lines - nonBlank)\nLongest line: \(longest) characters (line \(longestIndex))"
    }
}
