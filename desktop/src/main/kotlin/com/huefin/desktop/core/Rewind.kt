package com.huefin.desktop.core

import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId

/** Huefin Rewind: a recap of what this profile watched in a year, from the server's play history. */
data class Rewind(
    val year: Int,
    val hours: Double,
    val movies: Int,
    val episodes: Int,
    val shows: List<Pair<String, Int>>,
    val showIds: Map<String, String>,
    val genres: List<Pair<String, Int>>,
    val months: List<Int>,
    val topMovies: List<Pair<BaseItem, String>>,
    val biggestDay: Pair<LocalDate, Int>?,
    val firstOfYear: BaseItem?,
) {
    val titles get() = movies + episodes
    val busiestMonth: Int? get() = months.indices.maxByOrNull { months[it] }?.takeIf { months[it] > 0 }
    val persona: String get() {
        if (titles == 0) return "A fresh start"
        if (episodes > movies * 4) return "The Binger"
        if (movies > episodes) return "The Cinephile"
        val g = genres.firstOrNull()?.first?.lowercase() ?: ""
        return when {
            "horror" in g || "thriller" in g -> "The Night Owl"
            "comedy" in g -> "The Laugh Chaser"
            "animation" in g || "family" in g -> "The Kid at Heart"
            "documentary" in g -> "The Curious One"
            else -> "The All-Rounder"
        }
    }

    companion object {
        fun parse(s: String?): Instant? = s?.let {
            runCatching { OffsetDateTime.parse(it).toInstant() }.getOrNull() ?: runCatching { Instant.parse(it) }.getOrNull()
        }

        fun build(year: Int, items: List<BaseItem>): Rewind {
            val zone = ZoneId.systemDefault()
            var hours = 0.0; var movies = 0; var episodes = 0
            val shows = mutableMapOf<String, Int>(); val ids = mutableMapOf<String, String>()
            val genres = mutableMapOf<String, Int>(); val days = mutableMapOf<LocalDate, Int>()
            val months = MutableList(12) { 0 }
            val dated = mutableListOf<Pair<BaseItem, Instant>>()
            for (item in items) {
                val at = parse(item.userData?.lastPlayedDate) ?: continue
                val day = at.atZone(zone).toLocalDate()
                if (day.year != year) continue
                dated += item to at
                val plays = maxOf(1, item.userData?.playCount ?: 1)
                item.runTimeTicks?.let { hours += it / 36_000_000_000.0 * plays }
                if (item.type == "Episode") {
                    episodes++
                    item.seriesName?.let { s -> shows[s] = (shows[s] ?: 0) + 1; item.seriesId?.let { ids[s] = it } }
                } else movies++
                item.genres?.forEach { genres[it] = (genres[it] ?: 0) + 1 }
                months[day.monthValue - 1]++
                days[day] = (days[day] ?: 0) + 1
            }
            val top = dated.filter { it.first.type == "Movie" }
                .sortedWith(compareByDescending<Pair<BaseItem, Instant>> { it.first.userData?.playCount ?: 1 }.thenByDescending { it.second })
                .take(5).map { (item, at) ->
                    val n = item.userData?.playCount ?: 1
                    item to (if (n > 1) "Watched $n times" else at.atZone(zone).toLocalDate().let { "${it.month.name.take(3).lowercase().replaceFirstChar(Char::uppercase)} ${it.dayOfMonth}" })
                }
            return Rewind(
                year, hours, movies, episodes,
                shows.entries.sortedByDescending { it.value }.map { it.key to it.value }, ids,
                genres.entries.sortedByDescending { it.value }.map { it.key to it.value },
                months, top,
                days.maxByOrNull { it.value }?.takeIf { it.value > 1 }?.toPair(),
                dated.minByOrNull { it.second }?.first,
            )
        }
    }
}

suspend fun JellyfinClient.rewind(year: Int): Rewind {
    val all = mutableListOf<BaseItem>()
    var start = 0
    while (start < 20_000) {
        val page = runCatching {
            browse(mapOf("recursive" to "true", "includeItemTypes" to "Movie,Episode", "filters" to "IsPlayed",
                "sortBy" to "DatePlayed", "sortOrder" to "Descending", "fields" to "Genres",
                "startIndex" to start.toString(), "limit" to "500"))
        }.getOrNull() ?: break
        all += page.items
        if (page.items.size < 500) break
        val last = Rewind.parse(page.items.lastOrNull()?.userData?.lastPlayedDate)
        if (last != null && last.atZone(ZoneId.systemDefault()).year < year) break
        start += 500
    }
    return Rewind.build(year, all)
}
