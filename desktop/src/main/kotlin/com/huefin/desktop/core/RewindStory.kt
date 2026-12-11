package com.huefin.desktop.core

import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.serialization.Serializable

/**
 * Huefin Rewind as the server (Huefin DJ plugin) works it out, so every app shows the same recap. Without the plugin,
 * Huefin falls back to what it can work out itself from last-played dates (fewer slides, no sharing).
 */
@Serializable
data class RewindData(
    val year: Int,
    val estimatedBefore: String? = null,
    val minutes: Int = 0,
    val titles: Int = 0,
    val movies: Int = 0,
    val episodes: Int = 0,
    val shows: Int = 0,
    val rewatches: Int = 0,
    val liveMinutes: Int = 0,
    val months: List<Int> = List(12) { 0 },
    val topShows: List<Top> = emptyList(),
    val topMovies: List<Top> = emptyList(),
    val topGenres: List<Genre> = emptyList(),
    val busiestDay: Day? = null,
    val binge: Binge? = null,
    val first: Ref? = null,
    val lateNightPercent: Int = 0,
    val favoriteDevice: String? = null,
    val persona: Persona = Persona("", ""),
    val percentile: Int? = null,
    val sharing: Boolean = false,
    val sharers: Int = 0,
    val server: Server = Server(),
    val twin: Twin? = null,
    val awards: List<Award> = emptyList(),
    /** Worked out on this device because the server doesn't have the Huefin DJ plugin. */
    val offline: Boolean = false,
) {
    @Serializable data class Top(val id: String = "", val name: String = "", val count: Int = 0, val minutes: Int = 0)
    @Serializable data class Genre(val name: String = "", val count: Int = 0)
    @Serializable data class Day(val date: String = "", val minutes: Int = 0, val titles: Int = 0)
    @Serializable data class Binge(val id: String = "", val name: String = "", val episodes: Int = 0, val date: String = "")
    @Serializable data class Ref(val id: String = "", val name: String = "", val date: String? = null)
    @Serializable data class Persona(val name: String = "", val blurb: String = "")
    @Serializable data class Server(val people: Int = 0, val hours: Int = 0, val topShow: Ref? = null, val topMovie: Ref? = null)
    @Serializable data class Twin(val name: String = "", val shared: Int = 0, val titles: List<Ref> = emptyList())
    @Serializable data class Award(val title: String = "", val name: String = "", val detail: String = "", val you: Boolean = false)

    val hours: Int get() = Math.round(minutes / 60.0).toInt()

    val busiestMonth: Int? get() = months.indices.maxByOrNull { months[it] }?.takeIf { months[it] > 0 }

    /** "Numbers before October 4 are estimates", when part of the year only has last-played dates. */
    val estimateNote: String? get() {
        if (offline) return "Worked out on this device. Ask your server's admin to install the Huefin DJ plugin for the full recap."
        val d = estimatedBefore?.let { day(it) } ?: return null
        if (!d.isAfter(LocalDate.of(year, 1, 1))) return null
        return "Before ${d.month.getDisplayName(TextStyle.FULL, Locale.getDefault())} ${d.dayOfMonth}, Huefin only knows the last time you played each title, so those months are estimates."
    }

    /** The slides of the story, in order; ones without anything to say are left out. */
    val slides: List<RewindSlide> get() = buildList {
        add(RewindSlide.Intro); add(RewindSlide.Hours)
        if (busiestMonth != null) add(RewindSlide.Months)
        if (topShows.isNotEmpty()) add(RewindSlide.TopShows)
        if (topMovies.isNotEmpty()) add(RewindSlide.TopMovies)
        if (topGenres.isNotEmpty()) add(RewindSlide.Genres)
        if (binge != null || busiestDay != null) add(RewindSlide.BigDays)
        if (first != null || favoriteDevice != null || rewatches > 0) add(RewindSlide.LittleThings)
        add(RewindSlide.Persona)
        if (!offline && server.people >= 2) add(RewindSlide.Together)
        add(RewindSlide.Summary)
    }

    companion object {
        fun day(s: String): LocalDate? = runCatching { LocalDate.parse(s, DateTimeFormatter.ISO_LOCAL_DATE) }.getOrNull()
        fun monthName(i: Int): String = java.time.Month.of(i.coerceIn(0, 11) + 1).getDisplayName(TextStyle.FULL, Locale.getDefault())
        fun pretty(s: String): String = day(s)?.let {
            "${it.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.getDefault())}, ${it.month.getDisplayName(TextStyle.FULL, Locale.getDefault())} ${it.dayOfMonth}"
        } ?: s

        /** The recap Huefin works out on its own (last-played dates only). */
        fun fromLocal(r: Rewind): RewindData = RewindData(
            year = r.year,
            minutes = (r.hours * 60).toInt(),
            titles = r.titles,
            movies = r.movies,
            episodes = r.episodes,
            shows = r.shows.size,
            rewatches = r.topMovies.count { (it.first.userData?.playCount ?: 1) > 1 },
            months = r.months,
            topShows = r.shows.take(5).map { Top(r.showIds[it.first] ?: "", it.first, it.second, 0) },
            topMovies = r.topMovies.map { Top(it.first.id, it.first.name ?: "", it.first.userData?.playCount ?: 1, 0) },
            topGenres = r.genres.take(5).map { Genre(it.first, it.second) },
            busiestDay = r.biggestDay?.let { Day(it.first.toString(), 0, it.second) },
            first = r.firstOfYear?.let { f -> Ref(f.seriesId ?: f.id, f.seriesName?.let { "$it: ${f.name ?: ""}" } ?: (f.name ?: "")) },
            persona = Persona(r.persona, ""),
            offline = true,
        )
    }
}

enum class RewindSlide { Intro, Hours, Months, TopShows, TopMovies, Genres, BigDays, LittleThings, Persona, Together, Summary }

/** When Rewind is out: all of December and January (January shows the year that just ended). Past years stay in Settings. */
object RewindSeason {
    const val FIRST_YEAR = 2026

    fun featuredYear(now: LocalDate = LocalDate.now(ZoneId.systemDefault())): Int? = when {
        now.monthValue == 12 -> now.year
        now.monthValue == 1 && now.year - 1 >= FIRST_YEAR -> now.year - 1
        else -> null
    }

    /** Years to offer in Settings, newest first: this year's Rewind (in season) and every finished one since 2026. */
    fun years(now: LocalDate = LocalDate.now(ZoneId.systemDefault())): List<Int> {
        val list = (FIRST_YEAR until now.year).reversed().toMutableList()
        featuredYear(now)?.let { if (it !in list) list.add(0, it) }
        return list
    }
}

/** This profile's Rewind: from the server when it has the Huefin DJ plugin, otherwise worked out here. */
suspend fun JellyfinClient.rewindStory(year: Int): RewindData? {
    runCatching { JellyfinJson.decodeFromString<RewindData>(send("HuefinDJ/Rewind/$year", method = "GET")) }.getOrNull()?.let { return it }
    val local = runCatching { rewind(year) }.getOrNull() ?: return null
    return if (local.titles > 0) RewindData.fromLocal(local) else null
}

suspend fun JellyfinClient.setRewindSharing(share: Boolean): Boolean =
    runCatching { send("HuefinDJ/Rewind/Sharing", mapOf("share" to share.toString())) }.isSuccess
