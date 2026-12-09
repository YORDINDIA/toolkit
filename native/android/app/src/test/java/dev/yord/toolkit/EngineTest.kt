package dev.yord.toolkit

import org.junit.Assert.*
import org.junit.Test

class EngineTest {
    @Test fun allRoutesAreUnique() {
        assertEquals(Tool.entries.size, Tool.entries.map { it.slug }.distinct().size)
    }
    @Test fun utf8AndUriModes() {
        for (s in listOf("", "e\u0301", "🧰", "\n/;?+$", "नमस्ते")) {
            assertEquals(s, Engine.run(Tool.BASE64_DECODE, Engine.run(Tool.BASE64, s, true)))
            assertEquals(s, Engine.run(Tool.URL_DECODE, Engine.run(Tool.URL_ENCODE, s)))
        }
        assertEquals("/%2f?", Engine.run(Tool.URL_DECODE, "/%2f?", true))
        assertEquals("���", Engine.run(Tool.BASE64_DECODE, "7aCA"))
    }
    @Test fun invalidInputsAreErrors() {
        listOf("%", "%ab", "%E0%80%80", "%ED%A0%80", "%F4%90%80%80").forEach {
            assertThrows(IllegalArgumentException::class.java) { Engine.run(Tool.URL_DECODE, it) }
        }
        assertThrows(IllegalArgumentException::class.java) { Engine.run(Tool.LINES, "a".repeat(Engine.LIMIT + 1)) }
    }
    @Test fun analyticsRespectWebSemantics() {
        assertEquals("Words: 2\nUnique words: 1", Engine.run(Tool.WORDS, "Hi hi 123"))
        assertEquals("Characters: 3\nWithout spaces: 2\nBytes: 5", Engine.run(Tool.CHARACTERS, "🧰 "))
        assertEquals(" a \nb", Engine.run(Tool.REMOVE_EMPTY, " a \r\n\nb\n"))
        assertEquals("Lines: 1\nNon-blank: 0\nBlank: 1\nLongest line: 0 characters (line 0)", Engine.run(Tool.LINES, ""))
        assertEquals("&amp;amp;", Engine.run(Tool.HTML, "&amp;"))
    }
}
