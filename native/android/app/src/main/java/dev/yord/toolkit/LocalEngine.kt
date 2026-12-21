package dev.yord.toolkit

import androidx.core.net.toUri
import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.util.Base64
import android.webkit.*
import androidx.compose.runtime.*
import java.io.ByteArrayInputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.*
import org.json.JSONArray
import org.json.JSONObject

internal const val ORIGIN = "https://appassets.androidplatform.net"
internal class LocalEngine(val context: Context) : WebViewClient() {
    private val resolver = context.contentResolver
    private val inputs = ConcurrentHashMap<String, Uri>()
    private var port: WebMessagePort? = null
    var receive: (JSONObject) -> Unit = {}
    var failure: (String) -> Unit = {}
    @SuppressLint("SetJavaScriptEnabled")
    fun create(chrome: WebChromeClient): WebView = WebView(context).apply {
        settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            domStorageEnabled = false
            blockNetworkLoads = true
        }
        webViewClient = this@LocalEngine
        webChromeClient = chrome
        loadUrl("$ORIGIN/index.html")
    }
    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
        val url = request.url
        if (url.scheme == "data" || url.scheme == "blob") return null
        val path = url.path.orEmpty()
        val missing = WebResourceResponse("text/plain", "UTF-8", 404, "Unavailable", emptyMap(), ByteArrayInputStream(byteArrayOf()))
        if (url.scheme != "https" || url.authority != ORIGIN.toUri().authority || ".." in path) return missing
        return try {
            val file = inputs[path]
            if (file != null) WebResourceResponse(resolver.getType(file) ?: "application/octet-stream", null,
                resolver.openInputStream(file) ?: return missing)
            else {
                val ext = path.substringAfterLast('.')
                val mime = when (ext) {
                    "js", "mjs" -> "application/javascript"
                    "wasm" -> "application/wasm"
                    "woff2" -> "font/woff2"
                    else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "application/octet-stream"
                }
                val data = context.assets.open("runtime$path")
                if (path == "/index.html") {
                    val nonce = UUID.randomUUID().toString()
                    val html = data.bufferedReader().use { it.readText() }.replace("TOOLKIT_NONCE", nonce)
                    WebResourceResponse("text/html", "UTF-8", html.byteInputStream())
                } else WebResourceResponse(mime, null, data)
            }
        } catch (_: Exception) { missing }
    }
    override fun onPageFinished(view: WebView, url: String) {
        if (url != "$ORIGIN/index.html" || port != null) return
        val pair = view.createWebMessageChannel()
        port = pair[0]
        pair[0].setWebMessageCallback(object : WebMessagePort.WebMessageCallback() {
            override fun onMessage(port: WebMessagePort, message: WebMessage) {
                runCatching { receive(JSONObject(message.data!!)) }.onFailure { failure("Could not read the tool response.") }
            }
        })
        view.postWebMessage(WebMessage("toolkit", arrayOf(pair[1])), ORIGIN.toUri())
    }
    fun send(action: String, data: JSONObject = JSONObject()) {
        port?.postMessage(WebMessage(data.put("type", action).toString()))
    }
    fun close() {
        port?.close()
        port = null
        inputs.clear()
    }
    fun files(uris: List<Uri>, folder: Boolean): JSONArray {
        val paths = mutableMapOf<String, Uri>()
        val files = JSONArray()
        fun add(uri: Uri, prefix: String) {
            require(uri.scheme == "content")
            val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            } ?: "input"
            val path = "/input/" + UUID.randomUUID()
            paths[path] = uri
            files.put(JSONObject().put("path", path).put("name", name).put("mime", resolver.getType(uri))
                .put("relative", if (folder) prefix + name else ""))
        }
        val visited = hashSetOf<String>()
        fun walk(tree: Uri, id: String, prefix: String) {
            if (!visited.add(id)) return
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
            val columns = arrayOf("document_id", "_display_name", "mime_type")
            checkNotNull(resolver.query(children, columns, null, null, null)).use { cursor ->
                while (cursor.moveToNext()) {
                    val child = cursor.getString(0)
                    if (cursor.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR)
                        walk(tree, child, prefix + cursor.getString(1) + "/")
                    else add(DocumentsContract.buildDocumentUriUsingTree(tree, child), prefix)
                }
            }
        }
        for (uri in uris) {
            if (folder) walk(uri, DocumentsContract.getTreeDocumentId(uri), "") else add(uri, "")
        }
        inputs.clear()
        inputs.putAll(paths)
        return files
    }
}

// Only write a blob after the system picker has returned a destination.
internal class DocumentWriter(private val engine: LocalEngine, private val scope: CoroutineScope) {
    private var output: OutputStream? = null
    private var offset = 0L
    var size = 0L
    var saving by mutableStateOf(false)
    fun start(uri: Uri?) {
        if (uri == null || uri.scheme != "content") { finish(); return }
        saving = true
        step { output = checkNotNull(engine.context.contentResolver.openOutputStream(uri, "wt")) }
    }
    fun chunk(message: JSONObject) {
        if (!saving) return
        step {
            check(message.getLong("offset") == offset)
            val bytes = Base64.decode(message.getString("data"), Base64.DEFAULT)
            check(bytes.isNotEmpty() && offset + bytes.size <= size)
            checkNotNull(output).write(bytes)
            offset += bytes.size
        }
    }
    private var active: Job? = null
    private fun step(block: () -> Unit) {
        active = scope.launch {
            try {
                withContext(Dispatchers.IO) { block() }
                if (offset == size) {
                    withContext(Dispatchers.IO) { output?.close() }
                    finish()
                } else engine.send("read", JSONObject().put("offset", offset))
            } catch (e: Exception) {
                finish()
                if (e !is CancellationException) engine.failure("Could not save the complete file. Check available space and try again.")
            }
        }
    }
    fun dispose() {
        val job = active
        if (job == null) finish() else {
            job.cancel()
            job.invokeOnCompletion { runCatching { output?.close() } }
        }
    }
    private fun finish() {
        runCatching { output?.close() }
        output = null
        saving = false
        offset = 0
        engine.send("finish")
    }
}
