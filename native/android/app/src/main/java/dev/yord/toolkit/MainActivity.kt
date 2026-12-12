package dev.yord.toolkit

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.*

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme(colorScheme = if (androidx.compose.foundation.isSystemInDarkTheme())
                darkColorScheme(primary = Color(0xffa5df4b)) else lightColorScheme(primary = Color(0xff426900))) {
                Toolkit()
            }
        }
    }
}

// ViewModel survives rotation without saving pasted material in Bundle or on disk.
class Workspace : ViewModel() {
    var tool by mutableStateOf<Tool?>(null); private set
    var query by mutableStateOf("")
    var input by mutableStateOf(""); private set
    var option by mutableStateOf(false); private set
    var output by mutableStateOf<String?>(null); private set
    var error by mutableStateOf<String?>(null); private set
    var busy by mutableStateOf(false); private set
    private var pendingExport: String? = null
    var exportStatus by mutableStateOf<String?>(null); private set
    var exporting by mutableStateOf(false); private set
    fun shareResult(context: Context): Boolean {
        val snapshot = output ?: return false
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, snapshot)
            putExtra(Intent.EXTRA_TITLE, "ToolKit result")
        }
        context.startActivity(Intent.createChooser(intent, "Share result"))
        return true
    }

    fun copyResult(context: Context): Boolean {
        val snapshot = output ?: return false
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        clipboard.setPrimaryClip(ClipData.newPlainText("ToolKit result", snapshot))
        exportStatus = "Result copied to clipboard."
        return true
    }
    fun prepareExport(): Boolean {
        if (exporting || output == null) return false
        pendingExport = output; exporting = true; exportStatus = null
        return true
    }
    fun finishExport(uri: Uri?, resolver: ContentResolver) {
        val snapshot = pendingExport
        pendingExport = null
        if (uri == null || snapshot == null) { exporting = false; return }
        viewModelScope.launch {
            try {
                withContext(Dispatchers.IO) {
                    val stream = resolver.openOutputStream(uri, "wt") ?: throw java.io.IOException()
                    stream.bufferedWriter(Charsets.UTF_8).use { it.write(snapshot) }
                }
                exportStatus = "Text file saved."
            } catch (_: java.io.IOException) { exportStatus = "Could not save. Try a different destination." }
            catch (_: SecurityException) { exportStatus = "The destination did not allow saving." }
            finally { exporting = false }
        }
    }
    private var runner: Job? = null
    private fun invalidate() {
        runner?.cancel(); runner = null; busy = false; error = null; output = null; exportStatus = null
    }
    fun open(next: Tool?) { invalidate(); input = ""; option = false; tool = next }
    fun edit(next: String) {
        invalidate()
        if (next.length > Engine.LIMIT) error = "Input not changed. Paste at most 65,536 UTF-16 characters."
        else input = next
    }
    fun changeOption(next: Boolean) { invalidate(); option = next }
    fun run() {
        val selected = tool ?: return
        val text = input; val mode = option
        invalidate(); busy = true
        runner = viewModelScope.launch {
            try { output = withContext(Dispatchers.Default) { Engine.run(selected, text, mode) } }
            catch (e: IllegalArgumentException) { error = e.message ?: "Invalid input." }
            finally { if (isActive) busy = false }
        }
    }
}

@Composable
fun Toolkit(state: Workspace = viewModel()) {
    val context = LocalContext.current
    val resolver = context.contentResolver
    val saveText = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")) {
        state.finishExport(it, resolver)
    }
    val selected = state.tool
    BackHandler(enabled = selected != null) { state.open(null) }
    Surface(modifier = Modifier.fillMaxSize()) {
        if (selected == null) {
            Column(Modifier.safeDrawingPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("ToolKit", style = MaterialTheme.typography.headlineLarge, modifier = Modifier.semantics { heading() })
                Text("Offline tools • All processing stays on this device")
                OutlinedTextField(state.query, { state.query = it }, Modifier.fillMaxWidth().testTag("catalog-query"), singleLine = true, label = { Text("Search tools") })
                val matches = Tool.entries.filter { it.title.contains(state.query.trim(), true) || it.slug.contains(state.query.trim(), true) || it.group.contains(state.query.trim(), true) }
                if (matches.isEmpty()) Text("No matching tools. Try another name.")
                LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    items(matches, key = { it.slug }) { tool ->
                        OutlinedButton(onClick = { state.open(tool) }, modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.fillMaxWidth()) {
                                Text(tool.title); Text(tool.group, style = MaterialTheme.typography.labelSmall)
                            }
                        }
                    }
                }
            }
        } else {
            Column(Modifier.safeDrawingPadding().imePadding().verticalScroll(rememberScrollState()).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                TextButton(onClick = { state.open(null) }) { Text("Back to tools") }
                Text(selected.title, style = MaterialTheme.typography.headlineMedium, modifier = Modifier.semantics { heading() })
                OutlinedTextField(state.input, state::edit, Modifier.fillMaxWidth().testTag("tool-source"), label = { Text("Input") }, minLines = 3, maxLines = 8)
                selected.option?.let { label ->
                    Row(Modifier.fillMaxWidth().toggleable(state.option, role = Role.Switch, onValueChange = state::changeOption).heightIn(min = 48.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Switch(state.option, onCheckedChange = null); Text(label)
                    }
                }
                Button(onClick = state::run, enabled = !state.busy) { Text(if (state.busy) "Running…" else "Run tool") }
                state.error?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }) }
                state.output?.let {
                    Text("Result", style = MaterialTheme.typography.titleLarge, modifier = Modifier.semantics { heading(); liveRegion = LiveRegionMode.Polite })
                    if (it.isEmpty()) Text("Empty result") else SelectionContainer { Text(it.take(8192)) }
                    if (it.length > 8192) Text("Preview limited to 8,192 characters. Save the full result below.")
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { state.copyResult(context) }) { Text("Copy result") }
                        OutlinedButton(onClick = { state.shareResult(context) }) { Text("Share result") }
                    }
                    OutlinedButton(enabled = !state.exporting, onClick = {
                        if (state.prepareExport()) saveText.launch(selected.slug + ".txt")
                    }) { Text("Save text file") }
                    state.exportStatus?.let { status -> Text(status, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }) }
                }
            }
        }
    }
}
