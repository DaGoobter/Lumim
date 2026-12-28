package com.huefin.app.core

import com.huefin.app.playback.Track
import java.util.Locale

enum class SubtitleMode(val key: String, val label: String) {
    Off("off", "Off"), Forced("forced", "Forced only"), Always("always", "Always on"), ForeignAudio("foreignAudio", "When audio isn't my language")
}

/** Default audio and subtitle choices, applied when something starts playing. */
object TrackPrefs {
    val languages = listOf("eng" to "English", "spa" to "Spanish", "fre" to "French", "ger" to "German", "ita" to "Italian", "por" to "Portuguese",
        "jpn" to "Japanese", "kor" to "Korean", "chi" to "Chinese", "rus" to "Russian", "ara" to "Arabic", "hin" to "Hindi", "dut" to "Dutch",
        "swe" to "Swedish", "nor" to "Norwegian", "dan" to "Danish", "fin" to "Finnish", "pol" to "Polish", "tur" to "Turkish", "gre" to "Greek",
        "heb" to "Hebrew", "tha" to "Thai", "vie" to "Vietnamese", "ind" to "Indonesian", "tgl" to "Tagalog")
    private val aliases = mapOf("eng" to setOf("en"), "spa" to setOf("es"), "fre" to setOf("fra", "fr"), "ger" to setOf("deu", "de"), "ita" to setOf("it"),
        "por" to setOf("pt"), "jpn" to setOf("ja"), "kor" to setOf("ko"), "chi" to setOf("zho", "zh"), "rus" to setOf("ru"), "ara" to setOf("ar"),
        "hin" to setOf("hi"), "dut" to setOf("nld", "nl"), "swe" to setOf("sv"), "nor" to setOf("nob", "nno", "no", "nb"), "dan" to setOf("da"),
        "fin" to setOf("fi"), "pol" to setOf("pl"), "tur" to setOf("tr"), "gre" to setOf("ell", "el"), "heb" to setOf("he", "iw"), "tha" to setOf("th"),
        "vie" to setOf("vi"), "ind" to setOf("id", "in"), "tgl" to setOf("fil", "tl"))

    /** English unless another language is chosen: many files put a dub first (Polish, Russian…). */
    var audioLanguage: String get() = Prefs.string("track.audioLanguage")?.ifBlank { null } ?: "eng"; set(v) = Prefs.set("track.audioLanguage", v)
    var subtitleLanguage: String get() = Prefs.string("track.subtitleLanguage") ?: "eng"; set(v) = Prefs.set("track.subtitleLanguage", v)
    var subtitleMode: SubtitleMode get() = SubtitleMode.entries.firstOrNull { it.key == Prefs.string("track.subtitleMode") } ?: SubtitleMode.Forced
        set(v) = Prefs.set("track.subtitleMode", v.key)

    /** Our code for another spelling of a language ("fra", "en"). */
    fun codeFor(raw: String): String? = aliases.entries.firstOrNull { raw in it.value }?.key

    fun name(code: String) = languages.firstOrNull { it.first == code }?.second ?: code.uppercase()

    private fun matches(t: Track, code: String): Boolean {
        if (code.isEmpty()) return false
        t.language?.lowercase()?.let { l -> if (l == code || l in (aliases[code] ?: emptySet()) || l.substringBefore('-') in (aliases[code] ?: emptySet())) return true }
        val n = name(code)
        return t.label.contains(n, true) || Locale(code).displayLanguage.let { it.isNotEmpty() && t.label.contains(it, true) }
    }

    /** Returns (audio track id or null = keep, subtitle track id or null = off). */
    fun choose(audio: List<Track>, subs: List<Track>): Pair<String?, String?> {
        var audioPick: String? = null
        var playing = audio.firstOrNull { it.selected } ?: audio.firstOrNull()
        if (audioLanguage.isNotEmpty()) audio.firstOrNull { matches(it, audioLanguage) }?.let { audioPick = it.id; playing = it }
        val lang = subs.filter { matches(it, subtitleLanguage) }
        val forced = lang.firstOrNull { it.label.contains("forced", true) }?.id
        val full = lang.firstOrNull { !it.label.contains("forced", true) }?.id
        val sub = when (subtitleMode) {
            SubtitleMode.Off -> null
            SubtitleMode.Forced -> forced
            SubtitleMode.Always -> full ?: forced
            SubtitleMode.ForeignAudio -> if (playing != null && matches(playing!!, subtitleLanguage)) forced else full ?: forced
        }
        return audioPick to sub
    }

    // MARK: Choices remembered per show (pick once, every episode of the show starts the same way).
    private const val OFF = "\u0000off"
    fun rememberAudio(seriesId: String?, label: String) { if (seriesId != null) Prefs.set("show.audio.$seriesId", label) }
    fun rememberSubtitle(seriesId: String?, label: String?) { if (seriesId != null) Prefs.set("show.sub.$seriesId", label ?: OFF) }
    private fun norm(s: String) = s.lowercase().replace("default", "").replace("external", "").trim(' ', '·', '-')

    private fun langIs(raw: String?, code: String): Boolean {
        val l = raw?.lowercase()?.substringBefore('-') ?: return false
        return code.isNotEmpty() && (l == code || l in (aliases[code] ?: emptySet()) || codeFor(l) == code)
    }

    /** The phone's own language as one of our codes ("eng"), or "" if unknown. */
    private fun deviceCode(): String {
        val raw = runCatching { Locale.getDefault().isO3Language }.getOrNull()?.lowercase() ?: return ""
        return if (languages.any { it.first == raw }) raw else codeFor(raw) ?: codeFor(Locale.getDefault().language) ?: ""
    }

    /**
     * When the server converts, the stream carries only one sound track: the file's default unless we ask. Many files put
     * a dubbed track first (e.g. Russian before English), so pick the track chosen before for this show, else the
     * Settings language, else the phone's language. Null = keep the server's choice.
     */
    fun preferredServerAudio(streams: List<MediaStream>, seriesId: String?): Int? {
        if (streams.size < 2) return null
        if (seriesId != null) Prefs.string("show.audio.$seriesId")?.let { want ->
            streams.firstOrNull { s -> listOfNotNull(s.displayTitle, s.title).any { norm(it) == norm(want) } }?.index?.let { return it }
        }
        val code = audioLanguage.ifEmpty { deviceCode() }
        if (code.isEmpty()) return null
        return (streams.firstOrNull { langIs(it.language, code) && it.isDefault == true } ?: streams.firstOrNull { langIs(it.language, code) })?.index
    }

    fun choose(audio: List<Track>, subs: List<Track>, seriesId: String?): Pair<String?, String?> {
        var (a, s) = choose(audio, subs)
        if (seriesId == null) return a to s
        Prefs.string("show.audio.$seriesId")?.let { want -> audio.firstOrNull { norm(it.label) == norm(want) }?.let { a = it.id } }
        Prefs.string("show.sub.$seriesId")?.let { want ->
            if (want == OFF) s = null else subs.firstOrNull { norm(it.label) == norm(want) }?.let { s = it.id }
        }
        return a to s
    }
}
