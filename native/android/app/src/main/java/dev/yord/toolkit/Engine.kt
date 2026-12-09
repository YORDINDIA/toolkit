package dev.yord.toolkit

import java.util.Base64
import java.util.Locale

/** Native capabilities, not an index of tools that haven't been implemented. */
enum class Tool(val slug: String, val title: String, val group: String, val option: String? = null) {
    BASE64("base64", "Base64 Encoder", "Developer", "Add data URL prefix"),
    BASE64_DECODE("base64-decode", "Base64 Decoder", "Developer"),
    URL_ENCODE("url-encoder", "URL Encoder", "Developer", "Encode a full URI"),
    URL_DECODE("url-decoder", "URL Decoder", "Developer", "Decode a full URI"),
    HTML("html-entities", "HTML Encoder", "Developer"),
    WORDS("word-counter", "Word Counter", "Text"),
    CHARACTERS("character-counter", "Character Counter", "Text"),
    LINES("line-counter", "Line Counter", "Text"),
    REMOVE_EMPTY("remove-empty-lines", "Remove Empty Lines", "Text");
}

object Engine {
    const val LIMIT = 64 * 1024
    private const val hex = "0123456789ABCDEF"
    private const val uriExtra = ";,/?:@&=+$#"
    private val whitespace = Regex("[\\u0009-\\u000D\\u0020\\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF]")
    private val words = Regex("\\p{L}[\\p{L}\\p{N}'’-]*")
    private val newline = Regex("\\r?\\n")
    private val dataPrefix = Regex("^data:[^,]+,")
    private val alphabet = Regex("[A-Za-z0-9+/]*={0,2}")
    private fun String.isJsBlank() = all { whitespace.matches(it.toString()) }
    private fun utf8(text: String): ByteArray {
        // Like TextEncoder, replace isolated surrogates with U+FFFD rather than JVM '?'.
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            val c = text[i++]
            when {
                c.isHighSurrogate() && i < text.length && text[i].isLowSurrogate() -> out.append(c).append(text[i++])
                c.isSurrogate() -> out.append('\uFFFD')
                else -> out.append(c)
            }
        }
        return out.toString().toByteArray(Charsets.UTF_8)
    }
    // WHATWG TextDecoder consumes invalid sequences one maximal subpart at a time.
    private fun decodedText(bytes: ByteArray): String = buildString {
        var i = 0
        while (i < bytes.size) {
            val first = bytes[i++].toInt() and 255
            if (first < 128) { append(first.toChar()); continue }
            val width = when (first) { in 0xC2..0xDF -> 2; in 0xE0..0xEF -> 3; in 0xF0..0xF4 -> 4; else -> 0 }
            if (width == 0) { append('\uFFFD'); continue }
            var cp = first and (127 shr width)
            var read = 1
            while (read < width && i < bytes.size) {
                val b = bytes[i].toInt() and 255
                val low = if (read == 1 && first == 0xE0) 0xA0 else if (read == 1 && first == 0xF0) 0x90 else 0x80
                val high = if (read == 1 && first == 0xED) 0x9F else if (read == 1 && first == 0xF4) 0x8F else 0xBF
                if (b !in low..high) break
                i++; read++; cp = (cp shl 6) or (b and 63)
            }
            if (read != width) append('\uFFFD') else appendCodePoint(cp)
        }
    }.removePrefix("\uFEFF")
    private fun decodeUrl(text: String, fullUri: Boolean): String = buildString {
        var i = 0
        fun parseByte(at: Int): Int {
            require(at + 2 < text.length && text[at] == '%') { "Invalid percent-encoding." }
            val a = hex.indexOf(text[at + 1].uppercaseChar())
            val b = hex.indexOf(text[at + 2].uppercaseChar())
            require(a >= 0 && b >= 0) { "Invalid percent-encoding." }
            return a * 16 + b
        }
        while (i < text.length) {
            if (text[i] != '%') { append(text[i++]); continue }
            val byte = parseByte(i)
            val width = when (byte) { in 0..127 -> 1; in 0xC2..0xDF -> 2; in 0xE0..0xEF -> 3; in 0xF0..0xF4 -> 4; else -> throw IllegalArgumentException("Invalid UTF-8 percent sequence.") }
            if (width == 1) {
                if (fullUri && byte.toChar() in uriExtra) append(text, i, i + 3) else append(byte.toChar())
            } else {
                val bytes = ByteArray(width) { n -> parseByte(i + n * 3).toByte() }
                try { append(Charsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes))) }
                catch (_: java.nio.charset.CharacterCodingException) { throw IllegalArgumentException("Invalid UTF-8 percent sequence.") }
            }
            i += width * 3
        }
    }
    fun run(tool: Tool, input: String, option: Boolean = false): String {
        require(input.length <= LIMIT) { "Use at most 65,536 UTF-16 characters per run." }
        return when (tool) {
            Tool.BASE64 -> (if (option) "data:text/plain;base64," else "") +
                Base64.getEncoder().encodeToString(utf8(input))
            Tool.BASE64_DECODE -> {
                val clean = input.trim { whitespace.matches(it.toString()) }.replaceFirst(dataPrefix, "").replace(whitespace, "")
                require(clean.length % 4 == 0 && alphabet.matches(clean)) { "Invalid Base64: check the alphabet and padding." }
                val bytes = try { Base64.getDecoder().decode(clean) } catch (_: IllegalArgumentException) {
                    throw IllegalArgumentException("Invalid Base64: check the alphabet and padding.")
                }
                decodedText(bytes)
            }
            Tool.URL_ENCODE -> {
                require(Charsets.UTF_8.newEncoder().canEncode(input)) { "Input contains an unpaired UTF-16 surrogate." }
                buildString {
                    for (byte in input.toByteArray(Charsets.UTF_8)) {
                        val n = byte.toInt() and 255
                        val c = n.toChar()
                        if (c in 'A'..'Z' || c in 'a'..'z' || c in '0'..'9' ||
                            c in "-_.!~*'()" || (option && c in uriExtra)) append(c)
                        else append('%').append(hex[n ushr 4]).append(hex[n and 15])
                    }
                }
            }
            Tool.URL_DECODE -> decodeUrl(input, option)
            Tool.HTML -> input.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                .replace("\"", "&quot;").replace("'", "&#39;")
            Tool.WORDS -> {
                var count = 0
                val unique = HashSet<String>()
                for (word in words.findAll(input)) { count++; unique.add(word.value.lowercase(Locale.ROOT)) }
                "Words: $count\nUnique words: ${unique.size}"
            }
            Tool.CHARACTERS -> "Characters: ${input.length}\nWithout spaces: ${input.replace(whitespace, "").length}\nBytes: ${utf8(input).size}"
            Tool.LINES -> {
                val lines = input.split(newline)
                val blank = lines.count { it.isJsBlank() }
                var index = 0; var length = 0
                lines.forEachIndexed { i, l -> if (l.length > length) { length = l.length; index = i + 1 } }
                "Lines: ${lines.size}\nNon-blank: ${lines.size - blank}\nBlank: $blank\nLongest line: $length characters (line $index)"
            }
            Tool.REMOVE_EMPTY -> input.split(newline).filterNot { it.isJsBlank() }.joinToString("\n")
        }
    }
}

