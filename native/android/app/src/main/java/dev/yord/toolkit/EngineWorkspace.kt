package dev.yord.toolkit

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.webkit.*
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.*
import org.json.JSONArray
import org.json.JSONObject

private class Picker : WebChromeClient() {
    var files: ValueCallback<Array<Uri>>? = null
    var request: PermissionRequest? = null
    lateinit var select: (Boolean, Array<String>) -> Unit
    lateinit var ask: (Array<String>) -> Unit
    private val permissions = mapOf(PermissionRequest.RESOURCE_VIDEO_CAPTURE to Manifest.permission.CAMERA,
        PermissionRequest.RESOURCE_AUDIO_CAPTURE to Manifest.permission.RECORD_AUDIO)
    override fun onPermissionRequest(request: PermissionRequest) {
        val names = request.resources.mapNotNull { permissions[it] }
        if (this.request != null || request.origin.toString().trimEnd('/') != ORIGIN || names.size != request.resources.size) {
            request.deny()
            return
        }
        this.request = request
        ask(names.toTypedArray())
    }
    override fun onPermissionRequestCanceled(request: PermissionRequest) {
        if (this.request == request) this.request = null
    }
    override fun onShowFileChooser(view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
        files?.onReceiveValue(null)
        files = callback
        select(params.mode == FileChooserParams.MODE_OPEN_MULTIPLE, types(params.acceptTypes.toList()))
        return true
    }
}

private fun types(values: List<String>) = values.filter { '/' in it && ',' !in it }
    .ifEmpty { listOf("*/*") }.toTypedArray()

@Composable
internal fun EngineWorkspace(tool: Entry, initialText: String, open: (String) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val dark = isSystemInDarkTheme()
    val engine = remember { LocalEngine(context) }
    val picker = remember { Picker() }
    val writer = remember { DocumentWriter(engine, scope) }
    val view = remember { runCatching { engine.create(picker) }.getOrNull() }
    if (view == null) {
        Text("Enable or update Android System WebView to open this tool.", Modifier.padding(24.dp))
        return
    }
    var ready by remember { mutableStateOf(false) }
    var editor by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var progress by remember { mutableFloatStateOf(0f) }
    var error by remember { mutableStateOf<String?>(null) }
    var result by remember { mutableStateOf<JSONObject?>(null) }
    var text by remember { mutableStateOf(initialText) }
    var files by remember { mutableStateOf(JSONArray()) }
    val options = remember { mutableStateMapOf<String, Any>() }
    val scroll = rememberScrollState()
    fun reset() {
        if (busy || result != null) engine.send("reset")
        result = null
        error = null
        busy = false
        progress = 0f
    }
    fun selection(uris: List<Uri>, tree: Boolean = false) {
        val selected = uris.filter { it.scheme == "content" }
        picker.files?.let {
            picker.files = null
            it.onReceiveValue(if (selected.isEmpty()) null else selected.toTypedArray())
            return
        }
        if (editor && tree) {
            scope.launch {
                try {
                    val items = withContext(Dispatchers.IO) { engine.files(selected, true) }
                    error = if (selected.isNotEmpty() && items.length() == 0) "No files in this folder." else null
                    engine.send("directory", JSONObject().put("files", items))
                } catch (_: Exception) {
                    engine.send("directory")
                    error = "Unable to read this folder."
                }
            }
            return
        }
        if (selected.isEmpty()) return
        reset()
        files = JSONArray()
        busy = true
        scope.launch {
            try {
                files = withContext(Dispatchers.IO) { engine.files(selected, tree) }
                if (files.length() == 0) error = "No files in this folder."
            } catch (_: Exception) { error = "Unable to read the selection. Try another document." }
            finally { busy = false }
        }
    }
    val single = rememberLauncherForActivityResult(OpenDocument()) { selection(listOfNotNull(it)) }
    val multi = rememberLauncherForActivityResult(OpenMultipleDocuments()) { selection(it) }
    val folder = rememberLauncherForActivityResult(OpenDocumentTree()) { selection(listOfNotNull(it), tree = true) }
    val save = rememberLauncherForActivityResult(StartActivityForResult()) {
        writer.start(if (it.resultCode == Activity.RESULT_OK) it.data?.data else null)
    }
    val permission = rememberLauncherForActivityResult(RequestMultiplePermissions()) { grants ->
        picker.request?.let { if (grants.isNotEmpty() && grants.values.all { granted -> granted }) it.grant(it.resources) else it.deny() }
        picker.request = null
    }
    picker.ask = { permission.launch(it) }
    picker.select = { multiple, accept -> if (multiple) multi.launch(accept) else single.launch(accept) }
    engine.failure = { error = it; busy = false }
    engine.receive = { msg ->
        when (msg.getString("type")) {
            "connected" -> engine.send("open", JSONObject().put("id", tool.id).put("dark", dark))
            "ready" -> { ready = true; editor = msg.getBoolean("editor"); error = null }
            "directory" -> if (editor) { error = null; folder.launch(null) }
            "navigate" -> open(msg.getString("id"))
            "progress" -> progress = msg.optDouble("value", 0.0).toFloat().coerceIn(0f, 1f)
            "result" -> { result = msg; busy = false }
            "error" -> engine.failure(msg.getString("message"))
            "save" -> {
                writer.size = msg.getLong("size")
                save.launch(Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(msg.getString("mime").substringBefore(';')).putExtra(Intent.EXTRA_TITLE, msg.getString("name").substringAfterLast('/')))
            }
            "chunk" -> writer.chunk(msg)
        }
    }
    DisposableEffect(view) {
        onDispose {
            picker.files?.onReceiveValue(null)
            picker.request?.deny()
            engine.close()
            writer.dispose()
            view.destroy()
        }
    }
    LaunchedEffect(view) {
        delay(30000)
        if (!ready && error == null) error = "Tool loading timed out. Update Android System WebView and reopen this tool."
    }
    Column(if (editor) Modifier.fillMaxSize() else Modifier.fillMaxSize().verticalScroll(scroll).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (!ready && error == null || writer.saving) LinearProgressIndicator(Modifier.fillMaxWidth())
        if (ready && !editor) {
            Text(tool.description, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (tool.input == "text") OutlinedTextField(text, { reset(); text = it }, Modifier.fillMaxWidth().testTag("engine-input"),
                minLines = 4, maxLines = 10, label = { Text("Input") },
                placeholder = { Text(tool.raw.optString("hint", "Type or paste text")) })
            if (tool.input in listOf("file", "files", "folder")) {
                OutlinedButton({
                    if (tool.input == "folder") folder.launch(null)
                    else picker.select(tool.input == "files", types(tool.raw.optJSONArray("accepts").strings()))
                }, Modifier.fillMaxWidth(), enabled = !busy) {
                    Text(when (tool.input) { "folder" -> "Choose folder"; "files" -> "Choose files"; else -> "Choose file" })
                }
                if (tool.input == "folder") {
                    TextButton({ multi.launch(types(tool.raw.optJSONArray("accepts").strings())) }, enabled = !busy) {
                        Text("Select individual files")
                    }
                }
                if (files.length() > 0) Text(if (files.length() == 1) files.getJSONObject(0).getString("name") else "${files.length()} files selected")
            }
            fun value(key: String) = options[key] ?: tool.raw.optJSONObject("preset")?.opt(key)
                ?: tool.options.find { it.getString("key") == key }?.opt("default") ?: ""
            tool.options.forEach { opt ->
                val show = opt.optJSONObject("showWhen")
                val name = opt.getString("key")
                if (show == null || value(show.getString("key")).toString() == show.getString("equals")) key(name) {
                    Setting(opt, value(name)) { reset(); options[name] = it }
                    if (opt.has("help")) Text(opt.getString("help"), style = MaterialTheme.typography.bodySmall)
                }
            }
            if (options.isNotEmpty() || text.isNotEmpty() || files.length() > 0) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    if (options.isNotEmpty()) TextButton({ reset(); options.clear() }) { Text("Reset controls") }
                    TextButton({ reset(); text = ""; files = JSONArray(); options.clear() }) { Text("Clear all") }
                }
            }
            Button({
                focus.clearFocus()
                if (busy) reset() else {
                    reset()
                    val payload = JSONObject()
                    for ((name, v) in options) {
                        val opt = tool.options.first { it.getString("key") == name }
                        if (opt.getString("type") == "color") {
                            val color = v.toString().removePrefix("#")
                            if (!color.matches(Regex("[0-9a-fA-F]{6}"))) {
                                error = "Enter a six-digit hex color, such as #336699."
                                return@Button
                            }
                            payload.put(name, "#$color")
                        } else if (opt.getString("type") == "number") {
                            if (v == "") {
                                payload.put(name, "")
                                continue
                            }
                            val n = v.toString().toDoubleOrNull()
                            if (n == null || !n.isFinite() || n < opt.optDouble("min", -Double.MAX_VALUE) || n > opt.optDouble("max", Double.MAX_VALUE)) {
                                error = "Check the value for " + opt.getString("label")
                                return@Button
                            }
                            payload.put(name, n)
                        } else payload.put(name, v)
                    }
                    busy = true
                    engine.send("run", JSONObject().put("text", text).put("options", payload).put("files", files))
                }
            }, Modifier.fillMaxWidth().heightIn(min = 50.dp), enabled = !writer.saving &&
                (tool.input !in listOf("file","files","folder") || files.length() > 0)) { Text(if (busy) "Cancel" else "Run tool") }
            if (busy) {
                if (progress > 0f) LinearProgressIndicator({ progress }, Modifier.fillMaxWidth())
                else LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        }
        error?.let { Text(it, Modifier.padding(8.dp), color = MaterialTheme.colorScheme.error) }
        if (result != null) Text("Result", style = MaterialTheme.typography.titleLarge)
        val frame = when {
            editor -> Modifier.weight(1f)
            result?.optBoolean("preview") == true -> Modifier.height(300.dp)
            else -> Modifier.height(1.dp)
        }
        AndroidView(factory = { view }, modifier = frame.fillMaxWidth())
        result?.let { response -> ResultPanel(response) { engine.send("export", JSONObject().put("index", it)) } }
    }
}

@Composable
private fun Setting(opt: JSONObject, value: Any, update: (Any) -> Unit) {
    val label = opt.getString("label")
    val type = opt.getString("type")
    when (type) {
        "color" -> {
            val rgb = value.toString().removePrefix("#").takeIf { it.length == 6 }?.toIntOrNull(16)
            val preview = if (rgb == null) Color.Transparent else Color(rgb or 0xff000000.toInt())
            OutlinedTextField(value.toString(), update, Modifier.fillMaxWidth(), singleLine = true,
                label = { Text(label) }, isError = rgb == null, leadingIcon = {
                    Box(Modifier.size(26.dp).background(preview, CircleShape).border(1.dp, MaterialTheme.colorScheme.outline, CircleShape))
                })
            Row(Modifier.horizontalScroll(rememberScrollState())) {
                for (hex in listOf("#ffffff", "#18181b", "#dc2626", "#f97316", "#facc15", "#80cd00", "#0d9488", "#2563eb", "#9333ea")) {
                    IconButton({ update(hex) }, Modifier.semantics { contentDescription = "Choose $hex" }) {
                        Box(Modifier.size(30.dp).background(Color(hex.drop(1).toInt(16) or 0xff000000.toInt()), CircleShape)
                            .border(1.dp, MaterialTheme.colorScheme.outline, CircleShape))
                    }
                }
            }
        }
        "boolean" -> Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(label, Modifier.weight(1f))
            Switch(value == true, update)
        }
        "select" -> Box {
            var expanded by remember { mutableStateOf(false) }
            val choices = opt.getJSONArray("options").objects()
            val choice = choices.find { it.get("value") == value }
            OutlinedButton({ expanded = true }, Modifier.fillMaxWidth()) {
                Text(label, Modifier.weight(1f))
                Text((choice?.getString("label") ?: value.toString()) + "  ▾")
            }
            DropdownMenu(expanded, { expanded = false }) {
                choices.forEach { entry -> DropdownMenuItem({ Text(entry.getString("label")) }, {
                    expanded = false
                    update(entry.get("value"))
                }) }
            }
        }
        "range" -> {
            val min = opt.getDouble("min").toFloat()
            val max = opt.getDouble("max").toFloat()
            val step = opt.optDouble("step", 1.0)
            Text("$label   $value", style = MaterialTheme.typography.labelLarge)
            Slider(value.toString().toFloatOrNull() ?: min, {
                val d = min + kotlin.math.round((it - min) / step) * step
                update(kotlin.math.round(d * 1000000) / 1000000)
            }, valueRange = min..max)
        }
        else -> OutlinedTextField(value.toString(), update, Modifier.fillMaxWidth(), label = { Text(label) },
            minLines = if (type == "textarea") 3 else 1, singleLine = type != "textarea",
            visualTransformation = if (type == "password") PasswordVisualTransformation() else VisualTransformation.None,
            keyboardOptions = KeyboardOptions(keyboardType = when (type) {
                "password" -> KeyboardType.Password
                "number" -> KeyboardType.Decimal
                else -> KeyboardType.Text
            }))
    }
}

@Composable
private fun ResultPanel(result: JSONObject, export: (Int) -> Unit) {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val text = result.optString("text")
    if (result.has("notice")) Text(result.getString("notice"))
    if (text.isNotEmpty()) {
        Surface(shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainer) {
            SelectionContainer { Text(text, Modifier.fillMaxWidth().padding(14.dp)) }
        }
        if (result.optBoolean("truncated")) Text("Showing the beginning only. Save the file for the complete result.")
        else Row {
            TextButton({ clipboard.setText(AnnotatedString(text)) }) { Text("Copy result") }
            TextButton({ context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                .putExtra(Intent.EXTRA_TEXT, text), null)) }) { Text("Share result") }
        }
    }
    result.optJSONObject("metadata")?.let { data ->
        data.keys().forEach { name -> Text(name + "   " + data.optString(name), style = MaterialTheme.typography.bodySmall) }
    }
    result.getJSONArray("exports").objects().forEachIndexed { i, item ->
        OutlinedButton({ export(i) }, Modifier.fillMaxWidth()) { Text("Save " + item.getString("label")) }
    }
}
