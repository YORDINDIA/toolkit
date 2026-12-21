package dev.yord.toolkit

import android.webkit.WebChromeClient
import android.webkit.WebView
import android.widget.FrameLayout
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Rule
import org.junit.Test

class EngineTest {
    @get:Rule val app = createAndroidComposeRule<MainActivity>()

    @Test fun runCatalogInInstalledWebView() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val cases = instrumentation.context.assets.open("cases.json").bufferedReader().use { JSONObject(it.readText()) }
        val tools = readCatalog(instrumentation.targetContext)
        check(tools.map { it.id }.toSet().size == 546 && cases.length() == tools.size)
        val replies = LinkedBlockingQueue<JSONObject>()
        lateinit var engine: LocalEngine
        lateinit var view: WebView
        fun reply(): JSONObject {
            val response = checkNotNull(replies.poll(120, TimeUnit.SECONDS)) { "No WebView reply" }
            check(!response.has("message")) { response.toString() }
            return response
        }
        fun send(action: String, data: JSONObject = JSONObject()) {
            instrumentation.runOnMainSync { engine.send(action, data) }
        }
        fun run(id: String): JSONObject {
            send("open", JSONObject().put("id", id))
            check(reply().getString("id") == id)
            send("run", cases.getJSONObject(id))
            return reply().also { check(it.getString("type") == "result") }
        }
        instrumentation.runOnMainSync {
            engine = LocalEngine(app.activity)
            engine.receive = { if (it.getString("type") != "progress") replies.add(it) }
            engine.failure = { replies.add(JSONObject().put("message", it)) }
            view = engine.create(WebChromeClient())
            app.activity.addContentView(view, FrameLayout.LayoutParams(720, 1100))
        }
        val failures = mutableListOf<String>()
        try {
            check(reply().getString("type") == "connected")
            for (tool in tools) {
                if (tool.input in setOf("camera", "microphone", "screen")) continue
                try {
                    if (tool.id == "decrypt-text") cases.getJSONObject(tool.id).put("text", run("encrypt-text").getString("text"))
                    if (tool.id == "decrypt-file") {
                        run("encrypt-file")
                        send("export", JSONObject().put("index", 0))
                        val name = reply().getString("name")
                        send("read", JSONObject().put("offset", 0))
                        val path = "data:application/octet-stream;base64," + reply().getString("data")
                        send("finish")
                        cases.getJSONObject(tool.id).put("files", JSONArray().put(JSONObject().put("name", name)
                            .put("mime", "application/octet-stream").put("path", path)))
                    }
                    val result = run(tool.id)
                    check(result.optString("text").isNotEmpty() || result.optBoolean("preview") ||
                        result.has("notice") || result.has("metadata") || result.getJSONArray("exports").length() > 0)
                } catch (error: Exception) {
                    failures.add(tool.id + " " + error.message)
                    android.util.Log.e("ToolKit", failures.last())
                    if (error.message == "No WebView reply") break
                }
            }
        } finally {
            instrumentation.runOnMainSync {
                engine.close()
                (view.parent as android.view.ViewGroup).removeView(view)
                view.destroy()
            }
        }
        check(failures.isEmpty()) { failures.joinToString("\n") }
    }
}
