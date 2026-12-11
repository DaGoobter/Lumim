package com.huefin.desktop.admin

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items as gridItems
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.ImageSearch
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.huefin.desktop.core.AppState
import com.huefin.desktop.core.JellyfinClient
import com.huefin.desktop.core.JellyfinJson
import com.huefin.desktop.ui.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.async
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import java.time.LocalDate

// MARK: Server calls (admin only)

@Serializable data class ParentalRatingOption(val name: String? = null, val value: Int? = null)
@Serializable data class ExternalIdInfo(val name: String? = null, val key: String? = null, val type: String? = null, val urlFormatString: String? = null)
@Serializable data class MetadataEditorInfo(val parentalRatingOptions: List<ParentalRatingOption> = emptyList(), val externalIdInfos: List<ExternalIdInfo> = emptyList())
@Serializable data class ItemImageInfo(val imageType: String? = null, val imageIndex: Int? = null, val imageTag: String? = null, val width: Int? = null, val height: Int? = null)
@Serializable data class RemoteImageInfo(val providerName: String? = null, val url: String? = null, val thumbnailUrl: String? = null, val width: Int? = null,
    val height: Int? = null, val language: String? = null, val communityRating: Double? = null, val type: String? = null)
@Serializable data class RemoteImageResult(val images: List<RemoteImageInfo> = emptyList(), val totalRecordCount: Int? = null, val providers: List<String> = emptyList())

/** One Identify match, kept exactly as the server sent it so it can be sent straight back. */
class RemoteSearchResult(val raw: JsonObject) {
    val name get() = raw.str("Name")
    val year get() = raw.str("ProductionYear")?.toIntOrNull() ?: raw.str("PremiereDate")?.take(4)?.toIntOrNull()
    val imageUrl get() = raw.str("ImageUrl")
    val overview get() = raw.str("Overview")
    val provider get() = raw.str("SearchProviderName")
}

private fun JsonObject.str(k: String): String? = (this[k] as? JsonPrimitive)?.contentOrNull
private fun JsonObject.strings(k: String): List<String> = (this[k] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull } ?: emptyList()

/** Item types Jellyfin can look up again online (Identify). */
val identifiableTypes = setOf("Movie", "Series", "BoxSet", "MusicAlbum", "MusicArtist", "Person", "Book", "MusicVideo", "Trailer")

private val knownAdmins = java.util.concurrent.ConcurrentHashMap<String, Boolean>()
/** Like [isAdministrator], but remembers a yes so detail pages don't ask every time. */
suspend fun JellyfinClient.isAdministratorCached(): Boolean {
    val key = "$baseUrl|$userId"
    if (knownAdmins[key] == true) return true
    return isAdministrator().also { if (it) knownAdmins[key] = true }
}

/** The item exactly as the server stores it, every field included. */
suspend fun JellyfinClient.adminRawItem(itemId: String): JsonObject =
    JellyfinJson.parseToJsonElement(send("Users/$userId/Items/$itemId", method = "GET")).jsonObject
suspend fun JellyfinClient.adminSaveItem(itemId: String, item: JsonObject) { send("Items/$itemId", body = item) }
suspend fun JellyfinClient.adminEditorInfo(itemId: String): MetadataEditorInfo = get("Items/$itemId/MetadataEditor")
suspend fun JellyfinClient.adminRemoteSearch(type: String, itemId: String, name: String, year: Int?, ids: Map<String, String>): List<RemoteSearchResult> {
    val body = buildJsonObject {
        put("ItemId", itemId); put("IncludeDisabledProviders", true)
        put("SearchInfo", buildJsonObject {
            if (name.isNotBlank()) put("Name", name.trim())
            year?.let { put("Year", it) }
            put("ProviderIds", buildJsonObject { ids.forEach { (k, v) -> if (v.isNotBlank()) put(k, v.trim()) } })
        })
    }
    val arr = JellyfinJson.parseToJsonElement(send("Items/RemoteSearch/$type", body = body)) as? JsonArray ?: return emptyList()
    return arr.mapNotNull { (it as? JsonObject)?.let(::RemoteSearchResult) }
}
/** Applies a match. The server can take a while fetching the new details; a slow reply still means it's working on it. */
suspend fun JellyfinClient.adminApplyMatch(itemId: String, match: RemoteSearchResult, replaceImages: Boolean) {
    try { send("Items/RemoteSearch/Apply/$itemId", mapOf("replaceAllImages" to replaceImages.toString()), body = match.raw) }
    catch (e: java.net.SocketTimeoutException) { /* still working on it */ }
}
suspend fun JellyfinClient.adminImages(itemId: String): List<ItemImageInfo> = get("Items/$itemId/Images")
suspend fun JellyfinClient.adminRemoteImages(itemId: String, type: String): RemoteImageResult =
    get("Items/$itemId/RemoteImages", mapOf("type" to type, "includeAllLanguages" to "true", "limit" to "60"))
suspend fun JellyfinClient.adminDownloadImage(itemId: String, type: String, url: String) {
    try { send("Items/$itemId/RemoteImages/Download", mapOf("type" to type, "imageUrl" to url)) }
    catch (e: java.net.SocketTimeoutException) { /* still working on it */ }
}
suspend fun JellyfinClient.adminDeleteImage(itemId: String, type: String, index: Int) { send("Items/$itemId/Images/$type/$index", method = "DELETE") }

// MARK: Details form

private data class DetailsForm(
    val name: String = "", val originalTitle: String = "", val sortTitle: String = "", val year: String = "", val premiere: String = "",
    val overview: String = "", val tagline: String = "", val rating: String? = null, val community: String = "",
    val genres: List<String> = emptyList(), val tags: List<String> = emptyList(), val ids: Map<String, String> = emptyMap(), val locked: Boolean = false,
) {
    companion object {
        fun from(raw: JsonObject, idKeys: List<String>): DetailsForm {
            val pids = raw["ProviderIds"] as? JsonObject
            return DetailsForm(
                name = raw.str("Name") ?: "", originalTitle = raw.str("OriginalTitle") ?: "", sortTitle = raw.str("ForcedSortName") ?: "",
                year = raw.str("ProductionYear") ?: "", premiere = raw.str("PremiereDate")?.take(10) ?: "",
                overview = raw.str("Overview") ?: "", tagline = raw.strings("Taglines").firstOrNull() ?: "",
                rating = raw.str("OfficialRating")?.takeIf { it.isNotBlank() }, community = raw.str("CommunityRating") ?: "",
                genres = raw.strings("Genres"), tags = raw.strings("Tags"),
                ids = idKeys.associateWith { k -> pids?.entries?.firstOrNull { it.key.equals(k, true) }?.value?.let { (it as? JsonPrimitive)?.contentOrNull } ?: "" },
                locked = (raw["LockData"] as? JsonPrimitive)?.booleanOrNull ?: false,
            )
        }
    }

    /** What's wrong with the form, in plain words, or null when it can be saved. */
    fun problem(): String? = when {
        name.isBlank() -> "The title can't be empty."
        year.isNotBlank() && year.trim().toIntOrNull()?.takeIf { it in 1000..9999 } == null -> "The year should be four digits, like 1999."
        premiere.isNotBlank() && runCatching { LocalDate.parse(premiere.trim()) }.isFailure -> "Write the release date as year-month-day, like 1999-03-31."
        community.isNotBlank() && community.trim().replace(',', '.').toDoubleOrNull()?.takeIf { it in 0.0..10.0 } == null -> "The community rating should be a number from 0 to 10."
        else -> null
    }
}

/** [this] (the item as the server has it) with only the fields that changed between [old] and [new] replaced. */
private fun JsonObject.edited(old: DetailsForm, new: DetailsForm): JsonObject {
    val m = toMutableMap()
    fun text(v: String?): JsonElement = if (v.isNullOrBlank()) JsonNull else JsonPrimitive(v.trim())
    if (new.name != old.name) m["Name"] = JsonPrimitive(new.name.trim())
    if (new.originalTitle != old.originalTitle) m["OriginalTitle"] = text(new.originalTitle)
    if (new.sortTitle != old.sortTitle) m["ForcedSortName"] = text(new.sortTitle)
    if (new.year != old.year) m["ProductionYear"] = new.year.trim().toIntOrNull()?.let { JsonPrimitive(it) } ?: JsonNull
    if (new.premiere != old.premiere) m["PremiereDate"] =
        if (new.premiere.isBlank()) JsonNull else JsonPrimitive("${LocalDate.parse(new.premiere.trim())}T00:00:00.0000000Z")
    if (new.overview != old.overview) m["Overview"] = text(new.overview)
    if (new.tagline != old.tagline) m["Taglines"] = JsonArray((listOfNotNull(new.tagline.trim().ifBlank { null }) + strings("Taglines").drop(1)).map { JsonPrimitive(it) })
    if (new.rating != old.rating) m["OfficialRating"] = text(new.rating)
    if (new.community != old.community) m["CommunityRating"] = new.community.trim().replace(',', '.').toDoubleOrNull()?.let { JsonPrimitive(it) } ?: JsonNull
    if (new.genres != old.genres) m["Genres"] = JsonArray(new.genres.map { JsonPrimitive(it) })
    if (new.tags != old.tags) m["Tags"] = JsonArray(new.tags.map { JsonPrimitive(it) })
    if (new.ids != old.ids) {
        val p = (this["ProviderIds"] as? JsonObject)?.toMutableMap() ?: mutableMapOf()
        new.ids.forEach { (k, v) ->
            if (v != old.ids[k]) {
                p.keys.filter { it.equals(k, true) }.forEach { p.remove(it) }
                if (v.isNotBlank()) p[k] = JsonPrimitive(v.trim())
            }
        }
        m["ProviderIds"] = JsonObject(p)
    }
    if (new.locked != old.locked) m["LockData"] = JsonPrimitive(new.locked)
    return JsonObject(m)
}

private val friendlyIdType = mapOf("BoxSet" to "collection", "Series" to "show", "Season" to "season", "Episode" to "episode", "Movie" to "movie",
    "Album" to "album", "AlbumArtist" to "album artist", "Artist" to "artist", "OtherArtist" to "other artist", "ReleaseGroup" to "release group",
    "Track" to "track", "Person" to "person", "Book" to "book")

/** The ID boxes the server says apply to this item: (key, label). */
private fun idFields(info: MetadataEditorInfo?, itemType: String?): List<Pair<String, String>> =
    info?.externalIdInfos.orEmpty().filter { !it.key.isNullOrBlank() }.distinctBy { it.key!!.lowercase() }.map { e ->
        val kind = e.type?.takeIf { it != itemType }?.let { friendlyIdType[it] ?: it }
        e.key!! to ((e.name ?: e.key) + " ID" + (kind?.let { " ($it)" } ?: ""))
    }

// MARK: Editor

private val imageKinds = listOf("Primary" to "Poster", "Backdrop" to "Backdrops", "Logo" to "Logo", "Thumb" to "Thumb", "Banner" to "Banner")
private fun imageRatio(kind: String) = when (kind) { "Primary" -> 2f / 3f; "Logo" -> 2.6f; "Banner" -> 5.4f; else -> 16f / 9f }

/**
 * Admins only: change a title's details and IDs, fix a wrong match (Identify), and pick new posters and backdrops.
 * [onChanged] runs after anything is saved, so the page underneath can reload.
 */
@Composable
fun MetadataEditor(itemId: String, title: String, onClose: () -> Unit, onChanged: () -> Unit) {
    val c = AppState.client ?: return
    var tab by remember { mutableStateOf("Details") }
    var raw by remember { mutableStateOf<JsonObject?>(null) }
    var info by remember { mutableStateOf<MetadataEditorInfo?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var version by remember { mutableStateOf(0) }
    LaunchedEffect(itemId, version) {
        error = null
        val i = info ?: runCatching { c.adminEditorInfo(itemId) }.getOrNull()
        runCatching { c.adminRawItem(itemId) }.onSuccess { info = i; raw = it }.onFailure { error = it.message }
    }
    val changed = { version++; onChanged() }
    val type = raw?.str("Type")
    val tabs = listOfNotNull("Details", if (type in identifiableTypes) "Identify" else null, "Images")
    Column(Modifier.fillMaxSize().background(Hue.night)) {
        Row(Modifier.fillMaxWidth().padding(start = 8.dp, end = 16.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClose) { Icon(Icons.Filled.Close, "Close") }
            Column(Modifier.weight(1f).padding(start = 4.dp)) {
                Text("Edit metadata", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.ExtraBold)
                Text(raw?.str("Name") ?: title, color = Hue.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            tabs.forEach { t ->
                val on = t == tab
                Text(t, fontWeight = FontWeight.SemiBold, color = if (on) Hue.ink else Hue.text,
                    modifier = Modifier.clip(RoundedCornerShape(12.dp)).background(if (on) LocalHue.current else Hue.card).clickable { tab = t }.padding(horizontal = 16.dp, vertical = 9.dp))
            }
        }
        val r = raw
        Box(Modifier.fillMaxWidth().weight(1f)) {
            when {
                r == null && error != null -> Box(Modifier.fillMaxSize().padding(16.dp), Alignment.TopCenter) { ErrorBanner(error!!) { version++ } }
                r == null -> Box(Modifier.fillMaxSize(), Alignment.Center) { CircularProgressIndicator() }
                tab == "Identify" && type != null -> IdentifyTab(itemId, type, r, idFields(info, type), changed)
                tab == "Images" -> ImagesTab(itemId, changed)
                else -> DetailsTab(itemId, r, info, changed)
            }
        }
    }
}

@Composable
private fun EditorList(content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp, 0.dp, 16.dp, 40.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp), content = content)
}

@Composable
private fun EditField(label: String, value: String, onChange: (String) -> Unit, modifier: Modifier = Modifier, placeholder: String = "", lines: Int = 1) {
    Column(modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
        Text(label, style = MaterialTheme.typography.labelMedium, color = Hue.secondaryText)
        OutlinedTextField(value, onChange, Modifier.fillMaxWidth(), placeholder = { if (placeholder.isNotEmpty()) Text(placeholder) },
            singleLine = lines == 1, minLines = lines, shape = RoundedCornerShape(12.dp))
    }
}

@Composable
private fun StatusLine(text: String, bad: Boolean) {
    Text(text, color = if (bad) Hue.coral else Hue.mint, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.widthIn(max = 720.dp).fillMaxWidth().padding(8.dp))
}

@Composable
private fun DetailsTab(itemId: String, raw: JsonObject, info: MetadataEditorInfo?, onSaved: () -> Unit) {
    val c = AppState.client ?: return
    val ids = remember(info, raw) { idFields(info, raw.str("Type")) }
    val start = remember(raw, ids) { DetailsForm.from(raw, ids.map { it.first }) }
    var form by remember(start) { mutableStateOf(start) }
    var saving by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    val scope = rememberCoroutineScope()
    val ratings = remember(info, start) {
        val names = info?.parentalRatingOptions.orEmpty().mapNotNull { it.name?.takeIf { n -> n.isNotBlank() } }.distinct()
        listOf<Pair<String?, String>>(null to "None") + (listOfNotNull(start.rating).filter { it !in names } + names).map { it to it }
    }
    fun save() {
        form.problem()?.let { status = it to true; return }
        saving = true; status = null
        scope.launch {
            runCatching {
                val fresh = c.adminRawItem(itemId)   // the latest copy, so nothing changed elsewhere is lost
                c.adminSaveItem(itemId, fresh.edited(start, form))
            }.onSuccess { status = "Saved." to false; onSaved() }.onFailure { status = (it.message ?: "Couldn't save.") to true }
            saving = false
        }
    }
    EditorList {
        item {
            FormSection("Basics") {
                EditField("Title", form.name, { form = form.copy(name = it) })
                EditField("Original title", form.originalTitle, { form = form.copy(originalTitle = it) })
                EditField("Sort title", form.sortTitle, { form = form.copy(sortTitle = it) }, placeholder = "Leave empty to sort by the title")
                Row {
                    EditField("Year", form.year, { v -> form = form.copy(year = v.filter { it.isDigit() }.take(4)) }, Modifier.weight(1f), "e.g. 1999")
                    EditField("Release date", form.premiere, { form = form.copy(premiere = it) }, Modifier.weight(1f), "YYYY-MM-DD")
                }
                EditField("Tagline", form.tagline, { form = form.copy(tagline = it) })
                EditField("Overview", form.overview, { form = form.copy(overview = it) }, lines = 5)
            }
        }
        item {
            FormSection("Ratings") {
                FormPicker("Parental rating", form.rating, ratings) { form = form.copy(rating = it) }
                FormDivider()
                EditField("Community rating", form.community, { form = form.copy(community = it) }, placeholder = "0 to 10, e.g. 7.4")
            }
        }
        item { FormSection("Genres") { ChipEditor(form.genres, "Add a genre") { form = form.copy(genres = it) } } }
        item { FormSection("Tags") { ChipEditor(form.tags, "Add a tag") { form = form.copy(tags = it) } } }
        if (ids.isNotEmpty()) item {
            FormSection("External IDs", "Leave a box empty to remove that ID.") {
                ids.forEach { (key, label) -> EditField(label, form.ids[key] ?: "", { v -> form = form.copy(ids = form.ids + (key to v)) }) }
            }
        }
        item {
            FormSection(footer = "Stops a later refresh from overwriting your changes.") {
                FormToggle("Lock these details", form.locked) { form = form.copy(locked = it) }
            }
        }
        status?.let { (text, bad) -> item { StatusLine(text, bad) } }
        item {
            Row(Modifier.widthIn(max = 720.dp).fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                HueButton({ if (!saving) save() }, enabled = !saving && form != start) { Text(if (saving) "Saving…" else "Save") }
                if (form != start && !saving) SoftButton({ form = start; status = null }) { Text("Undo changes") }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ChipEditor(values: List<String>, placeholder: String, onChange: (List<String>) -> Unit) {
    var entry by remember { mutableStateOf("") }
    fun add() {
        val v = entry.trim()
        if (v.isNotEmpty() && values.none { it.equals(v, true) }) onChange(values + v)
        entry = ""
    }
    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (values.isEmpty()) Text("None yet", color = Hue.secondaryText, style = MaterialTheme.typography.bodySmall)
        else FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            values.forEach { v ->
                Row(Modifier.clip(RoundedCornerShape(50)).background(Hue.wash).clickable { onChange(values - v) }.padding(start = 12.dp, end = 8.dp, top = 6.dp, bottom = 6.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Text(v, style = MaterialTheme.typography.bodyMedium)
                    Spacer(Modifier.width(4.dp))
                    Icon(Icons.Filled.Close, "Remove $v", Modifier.size(16.dp), tint = Hue.secondaryText)
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(entry, { entry = it }, Modifier.weight(1f), placeholder = { Text(placeholder) }, singleLine = true, shape = RoundedCornerShape(12.dp),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { add() }))
            IconButton({ add() }, enabled = entry.isNotBlank()) { Icon(Icons.Filled.Add, "Add") }
        }
    }
}

// MARK: Identify

@Composable
private fun IdentifyTab(itemId: String, type: String, raw: JsonObject, idFields: List<Pair<String, String>>, onApplied: () -> Unit) {
    val c = AppState.client ?: return
    var name by remember { mutableStateOf(raw.str("Name") ?: "") }
    var year by remember { mutableStateOf(raw.str("ProductionYear") ?: "") }
    var ids by remember { mutableStateOf(mapOf<String, String>()) }
    var results by remember { mutableStateOf<List<RemoteSearchResult>?>(null) }
    var searching by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    var picked by remember { mutableStateOf<RemoteSearchResult?>(null) }
    var replaceImages by remember { mutableStateOf(true) }
    var applying by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    fun search() {
        if (searching) return
        searching = true; status = null; results = null
        scope.launch {
            runCatching { c.adminRemoteSearch(type, itemId, name, year.trim().toIntOrNull(), ids) }
                .onSuccess { results = it; if (it.isEmpty()) status = "No matches. Try another spelling, drop the year, or paste an ID." to true }
                .onFailure { status = (it.message ?: "The search didn't work.") to true }
            searching = false
        }
    }
    EditorList {
        item {
            FormSection("Find the right match", "Search by name and year, or paste an ID from a site like IMDb or TheMovieDb.") {
                EditField("Name", name, { name = it })
                EditField("Year", year, { v -> year = v.filter { it.isDigit() }.take(4) }, placeholder = "Optional")
                idFields.forEach { (key, label) -> EditField(label, ids[key] ?: "", { v -> ids = ids + (key to v) }, placeholder = "Optional") }
                Row(Modifier.padding(16.dp)) {
                    HueButton({ search() }, enabled = !searching && (name.isNotBlank() || ids.values.any { it.isNotBlank() })) {
                        Icon(Icons.Filled.Search, null); Text(if (searching) " Searching…" else " Search")
                    }
                }
            }
        }
        status?.let { (text, bad) -> item { StatusLine(text, bad) } }
        if (searching) item { Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { CircularProgressIndicator() } }
        results?.takeIf { it.isNotEmpty() }?.let { list ->
            item { Box(Modifier.widthIn(max = 720.dp).fillMaxWidth().padding(top = 14.dp)) { Eyebrow("${list.size} matches · tap the right one", Hue.secondaryText) } }
            items(list) { r ->
                Row(Modifier.widthIn(max = 720.dp).fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Hue.card).clickable { picked = r; replaceImages = true }.padding(10.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    RemoteImage(r.imageUrl, Modifier.width(70.dp).aspectRatio(2f / 3f).clip(RoundedCornerShape(10.dp)))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(r.name ?: "Untitled", fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(listOfNotNull(r.year?.toString(), r.provider).joinToString(" · "), color = Hue.secondaryText, style = MaterialTheme.typography.bodySmall)
                        r.overview?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Hue.secondaryText, maxLines = 4, overflow = TextOverflow.Ellipsis) }
                    }
                }
            }
        }
    }
    picked?.let { p ->
        AlertDialog({ if (!applying) picked = null }, containerColor = Hue.card,
            title = { Text("Use this match?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("Replace this title's details and artwork with this match?")
                    Text(listOfNotNull(p.name, p.year?.let { "($it)" }).joinToString(" "), fontWeight = FontWeight.Bold)
                    Row(Modifier.fillMaxWidth().clickable { replaceImages = !replaceImages }, verticalAlignment = Alignment.CenterVertically) {
                        Text("Replace existing images", Modifier.weight(1f))
                        Switch(replaceImages, { replaceImages = it }, colors = SwitchDefaults.colors(checkedTrackColor = LocalHue.current, checkedThumbColor = Hue.ink))
                    }
                }
            },
            confirmButton = {
                TextButton({
                    applying = true
                    scope.launch {
                        // The server can take a long time fetching the new details. Send the match and move on: a quick
                        // refusal still shows here, anything slower finishes in the background and the page reloads then.
                        val work = AppState.scope.async { runCatching { c.adminApplyMatch(itemId, p, replaceImages) } }
                        val quick = kotlinx.coroutines.withTimeoutOrNull(3000) { work.await() }
                        if (quick?.isFailure == true) status = (quick.exceptionOrNull()?.message ?: "Couldn't apply the match.") to true
                        else {
                            status = "Matched to ${p.name ?: "the new match"}. Updating in the background: the new details and artwork appear when the server has them." to false
                            results = null; onApplied()
                            if (quick == null) AppState.scope.launch { work.await(); onApplied() }
                        }
                        applying = false; picked = null
                    }
                }, enabled = !applying) { Text(if (applying) "Replacing…" else "Replace") }
            },
            dismissButton = { TextButton({ picked = null }, enabled = !applying) { Text("Cancel") } })
    }
}

// MARK: Images

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ImagesTab(itemId: String, onChanged: () -> Unit) {
    val c = AppState.client ?: return
    var images by remember { mutableStateOf<List<ItemImageInfo>?>(null) }
    var browsing by remember { mutableStateOf<Pair<String, String>?>(null) }
    var status by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    var deleting by remember { mutableStateOf<ItemImageInfo?>(null) }
    var version by remember { mutableStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(version) { runCatching { c.adminImages(itemId) }.onSuccess { images = it }.onFailure { status = (it.message ?: "Couldn't load images.") to true } }
    browsing?.let { (kind, label) ->
        RemoteImagePicker(itemId, kind, label, onBack = { browsing = null }) { browsing = null; status = "New ${label.lowercase().removeSuffix("s")} saved." to false; version++; onChanged() }
        return
    }
    EditorList {
        status?.let { (text, bad) -> item { StatusLine(text, bad) } }
        if (images == null) item { Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { CircularProgressIndicator() } }
        else imageKinds.forEach { (kind, label) ->
            item(key = kind) {
                val current = images.orEmpty().filter { it.imageType == kind }.sortedBy { it.imageIndex ?: 0 }
                FormSection(label) {
                    if (current.isEmpty()) Text("None", Modifier.padding(16.dp), color = Hue.secondaryText)
                    else FlowRow(Modifier.fillMaxWidth().padding(12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        current.forEach { img ->
                            val w = when (kind) { "Primary" -> 120.dp; "Banner" -> 300.dp; else -> 200.dp }
                            Column(Modifier.width(w), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Box(Modifier.fillMaxWidth().aspectRatio(imageRatio(kind)).clip(RoundedCornerShape(10.dp)).background(Hue.wash)) {
                                    RemoteImage(c.imageURL(itemId, "$kind/${img.imageIndex ?: 0}", 600, img.imageTag), Modifier.fillMaxSize(), ContentScale.Fit)
                                    IconButton({ deleting = img }, Modifier.align(Alignment.TopEnd).padding(4.dp).size(34.dp).background(Color.Black.copy(alpha = 0.55f), CircleShape)) {
                                        Icon(Icons.Filled.Delete, "Delete this image", Modifier.size(18.dp), tint = Hue.coral)
                                    }
                                }
                                if (img.width != null && img.height != null) Text("${img.width}×${img.height}", style = MaterialTheme.typography.labelSmall, color = Hue.secondaryText)
                            }
                        }
                    }
                    FormDivider()
                    FormRow("Browse online choices", icon = Icons.Filled.ImageSearch, chevron = true, onClick = { browsing = kind to label })
                }
            }
        }
    }
    deleting?.let { img ->
        AlertDialog({ deleting = null }, containerColor = Hue.card, title = { Text("Delete this image?") },
            text = { Text("It's removed from the server. You can pick a new one from the online choices afterwards.") },
            confirmButton = {
                TextButton({
                    deleting = null
                    scope.launch {
                        runCatching { c.adminDeleteImage(itemId, img.imageType ?: "Primary", img.imageIndex ?: 0) }
                            .onSuccess { status = "Image deleted." to false; version++; onChanged() }
                            .onFailure { status = (it.message ?: "Couldn't delete the image.") to true }
                    }
                }) { Text("Delete", color = Hue.coral) }
            },
            dismissButton = { TextButton({ deleting = null }) { Text("Cancel") } })
    }
}

@Composable
private fun RemoteImagePicker(itemId: String, kind: String, label: String, onBack: () -> Unit, onPicked: () -> Unit) {
    val c = AppState.client ?: return
    var result by remember { mutableStateOf<RemoteImageResult?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(kind) { runCatching { c.adminRemoteImages(itemId, kind) }.onSuccess { result = it }.onFailure { error = it.message ?: "Couldn't load choices." } }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back to images") }
            Column(Modifier.weight(1f)) {
                Text("Choose a new ${label.lowercase().removeSuffix("s")}", fontWeight = FontWeight.Bold, style = MaterialTheme.typography.titleMedium)
                result?.let { Text("${it.images.size} choices${if (it.providers.isNotEmpty()) " from " + it.providers.joinToString(", ") else ""}", color = Hue.secondaryText, style = MaterialTheme.typography.bodySmall) }
            }
        }
        val list = result?.images.orEmpty().filter { !it.url.isNullOrBlank() }
        when {
            error != null -> Text(error!!, Modifier.padding(16.dp), color = Hue.coral)
            result == null -> Box(Modifier.fillMaxSize(), Alignment.Center) { CircularProgressIndicator() }
            list.isEmpty() -> Text("No online choices found. Check that image downloaders are turned on for this library.", Modifier.padding(16.dp), color = Hue.secondaryText)
            else -> LazyVerticalGrid(GridCells.Adaptive(if (kind == "Primary") 130.dp else 220.dp), Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                gridItems(list) { img ->
                    Column(Modifier.clip(RoundedCornerShape(12.dp)).clickable(enabled = saving == null) {
                        val url = img.url ?: return@clickable
                        saving = url
                        scope.launch {
                            runCatching { c.adminDownloadImage(itemId, kind, url) }.onSuccess { onPicked() }.onFailure { error = it.message ?: "Couldn't save that image." }
                            saving = null
                        }
                    }, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Box(Modifier.fillMaxWidth().aspectRatio(imageRatio(kind)).clip(RoundedCornerShape(12.dp)).background(Hue.wash), Alignment.Center) {
                            RemoteImage(img.thumbnailUrl ?: img.url, Modifier.fillMaxSize(), ContentScale.Fit)
                            if (saving == img.url) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f)), Alignment.Center) { CircularProgressIndicator() }
                        }
                        Text(img.providerName ?: "Online", fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodySmall, maxLines = 1)
                        Text(listOfNotNull(if (img.width != null && img.height != null) "${img.width}×${img.height}" else null, img.language?.uppercase(),
                            img.communityRating?.takeIf { it > 0 }?.let { "★ %.1f".format(it) }).joinToString(" · "),
                            style = MaterialTheme.typography.labelSmall, color = Hue.secondaryText, maxLines = 1)
                    }
                }
            }
        }
    }
}
