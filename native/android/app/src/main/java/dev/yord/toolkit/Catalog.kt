package dev.yord.toolkit

import androidx.core.content.edit
import android.content.Context
import android.graphics.BitmapFactory
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

internal fun JSONArray.objects() = List(length()) { getJSONObject(it) }
internal fun JSONArray?.strings() = if (this == null) emptyList() else List(length()) { getString(it) }

internal class Entry(val raw: JSONObject, labels: Map<String, String>) {
    val id = raw.getString("id")
    val title = raw.getString("name")
    val description = raw.getString("description")
    val input = raw.getString("input")
    val categories = (listOf(raw.getString("category")) + raw.optJSONArray("alsoIn").strings()).map { labels.getValue(it) }
    val search = (listOf(title, id, description) + categories + raw.optJSONArray("keywords").strings()).joinToString(" ").lowercase()
    val options = raw.optJSONArray("options")?.objects().orEmpty()
    val featured = raw.optBoolean("featured")
}

internal fun readCatalog(context: Context): List<Entry> {
    val data = context.assets.open("catalog.json").bufferedReader().use { JSONObject(it.readText()) }
    val labels = data.getJSONArray("categories").objects().associate { it.getString("id") to it.getString("label") }
    val translations = data.getJSONObject("labels")
    return data.getJSONArray("tools").objects().map { raw ->
        val entry = Entry(raw, labels)
        for (option in entry.options) {
            val label = option.getString("label")
            if (translations.has(label)) option.put("label", translations.getString(label))
        }
        entry
    }
}

private enum class Shelf { All, Saved, Recent }

@Composable
fun Toolkit(state: Workspace = viewModel()) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("library", Context.MODE_PRIVATE) }
    val entries by produceState<List<Entry>?>(null) { value = withContext(Dispatchers.IO) { readCatalog(context) } }
    val tools = entries
    if (tools == null) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        return
    }
    val index = remember(tools) { tools.associateBy { it.id } }
    var saved by remember { mutableStateOf(prefs.getStringSet("saved", emptySet()).orEmpty().toSet()) }
    var recent by remember { mutableStateOf(prefs.getString("recent", "").orEmpty().split(",").filter { it in index }) }
    var current by rememberSaveable { mutableStateOf<String?>(null) }
    var full by rememberSaveable { mutableStateOf(false) }
    var shelf by rememberSaveable { mutableStateOf(Shelf.All) }
    var query by rememberSaveable { mutableStateOf("") }
    var group by rememberSaveable { mutableStateOf<String?>(null) }
    val scroll = rememberLazyListState()
    val focus = LocalFocusManager.current
    fun toggle(id: String) {
        saved = if (id in saved) saved - id else saved + id
        prefs.edit { putStringSet("saved", saved) }
    }
    fun open(id: String?) {
        focus.clearFocus()
        current = id
        full = false
        state.open(Tool.entries.find { it.slug == id })
        if (id != null) {
            recent = (listOf(id) + recent.filterNot { it == id }).take(24)
            prefs.edit { putString("recent", recent.joinToString(",")) }
        }
    }
    val tool = current?.let { index[it] }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().imePadding().widthIn(max = 840.dp).fillMaxSize()) {
            if (tool == null) {
                BackHandler(query.isNotEmpty() || group != null || shelf != Shelf.All) {
                    when {
                        query.isNotEmpty() -> query = ""
                        group != null -> group = null
                        else -> shelf = Shelf.All
                    }
                }
                Library(tools, saved, recent, shelf, query, group, scroll,
                    onShelf = { shelf = it; group = null; query = "" }, onQuery = { query = it },
                    onGroup = { group = it }, onOpen = { open(it) }, onStar = ::toggle,
                    clearHistory = { recent = emptyList(); prefs.edit { remove("recent") } })
            } else {
                BackHandler { open(null) }
                Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    TextButton(onClick = { open(null) }, modifier = Modifier.semantics { contentDescription = "Back to tools" }) {
                        Text("‹  Tools")
                    }
                    Text(tool.title, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Star(tool, tool.id in saved) { toggle(tool.id) }
                }
                HorizontalDivider()
                key(tool.id) {
                    val quick = Tool.entries.find { it.slug == tool.id }
                    if (quick != null && !full) {
                        LaunchedEffect(quick) { if (state.tool != quick) state.open(quick) }
                        QuickTextTool(state, quick) { full = true }
                    } else if (tool.id == "screen-recorder") {
                        ScreenRecorder()
                    } else {
                        EngineWorkspace(tool, initialText = if (quick != null) state.input else "", open = { if (it in index) open(it) })
                    }
                }
            }
        }
    }
}

@Composable
private fun ColumnScope.Library(
    tools: List<Entry>, saved: Set<String>, recent: List<String>, shelf: Shelf, query: String,
    group: String?, scroll: LazyListState, onShelf: (Shelf) -> Unit, onQuery: (String) -> Unit,
    onGroup: (String?) -> Unit, onOpen: (String) -> Unit, onStar: (String) -> Unit, clearHistory: () -> Unit
) {
    val colors = MaterialTheme.colorScheme
    val groups = remember(tools) { tools.flatMap { it.categories }.distinct().sorted() }
    val list = remember(tools, query, group, saved, recent, shelf) {
        val q = query.trim().lowercase()
        val words = q.split(Regex("\\s+"))
        tools.filter { t ->
            (group == null || group in t.categories) && words.all { it in t.search } &&
                when (shelf) {
                    Shelf.All -> true
                    Shelf.Saved -> t.id in saved
                    Shelf.Recent -> t.id in recent
                }
        }.sortedWith(compareBy<Entry> {
            when {
                q.isBlank() && shelf == Shelf.Recent -> recent.indexOf(it.id)
                q.isBlank() -> 0
                it.id == q || it.title.equals(q, true) -> 0
                it.title.startsWith(q, true) -> 1
                it.title.contains(q, true) -> 2
                else -> 3
            }
        }.thenBy { it.title.lowercase() })
    }
    LaunchedEffect(query, group, shelf) { scroll.scrollToItem(0) }
    Column(Modifier.padding(horizontal = 16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 8.dp)) {
            Text("ToolKit", Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            Text("●  On device", color = colors.primary, style = MaterialTheme.typography.labelLarge)
        }
        OutlinedTextField(query, onQuery, Modifier.fillMaxWidth().testTag("catalog-query"),
            singleLine = true, shape = RoundedCornerShape(18.dp), label = { Text("Search tools") },
            placeholder = { Text("Try PDF, compress, or JSON") },
            trailingIcon = { if (query.isNotEmpty()) TextButton(onClick = { onQuery("") }) { Text("Clear") } })
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(Shelf.entries.toList()) { item ->
                FilterChip(selected = shelf == item, onClick = { onShelf(item) },
                    label = { Text(when (item) { Shelf.All -> "All ${tools.size}"; Shelf.Saved -> "Saved ${saved.size}"; Shelf.Recent -> "Recent" }) })
            }
        }
    }
    LazyColumn(state = scroll, modifier = Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(bottom = 28.dp)) {
        if (query.isBlank() && shelf == Shelf.All && group == null) {
            item {
                Text("Quick actions", Modifier.padding(horizontal = 16.dp, vertical = 8.dp), style = MaterialTheme.typography.titleMedium)
                LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    items(tools.filter { it.featured }, key = { it.id }) { item ->
                        Surface(onClick = { onOpen(item.id) }, shape = RoundedCornerShape(20.dp), color = colors.surfaceContainer,
                            modifier = Modifier.width(148.dp)) {
                            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                ToolIcon(item)
                                Text(item.title, style = MaterialTheme.typography.titleSmall, minLines = 2, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            }
        }
        if (shelf == Shelf.All) item {
            LazyRow(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(groups) { label ->
                    FilterChip(group == label, onClick = { onGroup(if (group == label) null else label) }, label = { Text(label) })
                }
            }
        }
        item {
            Row(Modifier.padding(horizontal = 16.dp).heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("${group ?: shelf.name} · ${list.size}", Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleMedium)
                if (shelf == Shelf.Recent && recent.isNotEmpty()) TextButton(onClick = clearHistory) { Text("Clear history") }
            }
        }
        if (list.isEmpty()) item {
            Text(when {
                query.isNotBlank() -> "No matching tools. Try another name."
                shelf == Shelf.Saved -> "Tap the star next to a tool to save it here."
                else -> "Tools you open will appear here."
            }, Modifier.padding(24.dp), color = colors.onSurfaceVariant)
        }
        items(list, key = { it.id }) { item ->
            Row(Modifier.fillMaxWidth().clickable { onOpen(item.id) }.testTag("open-" + item.id)
                .padding(start = 16.dp, end = 6.dp, top = 12.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                ToolIcon(item)
                Column(Modifier.weight(1f).padding(horizontal = 14.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(item.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    Text(item.description, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
                Star(item, item.id in saved) { onStar(item.id) }
            }
        }
    }
}

@Composable
private fun ToolIcon(tool: Entry) {
    val assets = LocalContext.current.assets
    val icon by produceState<androidx.compose.ui.graphics.ImageBitmap?>(null, tool.id) {
        value = withContext(Dispatchers.IO) {
            runCatching { assets.open("runtime/icons/" + tool.id + ".webp").use { BitmapFactory.decodeStream(it)?.asImageBitmap() } }.getOrNull()
        }
    }
    Box(Modifier.size(44.dp).clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant), contentAlignment = Alignment.Center) {
        icon?.let { Image(it, null, Modifier.fillMaxSize()) } ?: Text(tool.title.take(1), color = MaterialTheme.colorScheme.primary)
    }
}

@Composable
private fun Star(tool: Entry, saved: Boolean, toggle: () -> Unit) {
    IconToggleButton(checked = saved, onCheckedChange = { toggle() }, modifier = Modifier.semantics {
        contentDescription = if (saved) "Unsave " + tool.title else "Save " + tool.title
    }) {
        Text(if (saved) "★" else "☆", style = MaterialTheme.typography.headlineSmall,
            color = if (saved) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
