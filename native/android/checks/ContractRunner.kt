package dev.yord.toolkit

import java.util.Base64

// Each UTF-8 value is base64-framed so tabs/newlines in fixtures remain data.
fun main() {
    val base64 = Base64.getDecoder()
    for (row in generateSequence(::readLine)) {
        val fields = row.split('\t')
        val tool = Tool.entries.single { it.slug == fields[0] }
        val source = String(base64.decode(fields[2]), Charsets.UTF_8)
        val result = runCatching { Engine.run(tool, source, fields[1] == "1") }
        if (result.isFailure) {
            check(result.exceptionOrNull() is IllegalArgumentException)
            println("ERROR")
        } else println("OK\t" + Base64.getEncoder().encodeToString(result.getOrThrow().toByteArray()))
    }
}
