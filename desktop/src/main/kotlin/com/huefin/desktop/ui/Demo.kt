package com.huefin.desktop.ui

import com.huefin.desktop.core.AppState
import kotlinx.coroutines.launch

/**
 * For Store screenshots only: HUEFIN_DEMO="server|user|password" signs in on its own, and HUEFIN_DEMO_ROUTE opens a
 * page (home, library, live, search, settings, item:<id>, path:<route>). Unset in normal use, so this does nothing.
 */
object Demo {
    val on = System.getenv("HUEFIN_DEMO") != null

    suspend fun start() {
        val spec = System.getenv("HUEFIN_DEMO") ?: return
        val (server, user, pw) = spec.split('|').let { Triple(it[0], it.getOrElse(1) { "" }, it.getOrElse(2) { "" }) }
        if (AppState.client == null) runCatching { AppState.login(server, user, pw) }.onFailure { System.err.println("demo login failed: $it") }
    }

    /** Called once the signed-in pages are showing. */
    fun open() {
        // HUEFIN_DEMO_NAV picks the navigation style for this run only (floating, attached, topbar, compact).
        when (System.getenv("HUEFIN_DEMO_NAV")) {
            "attached" -> Look.navStyle = Look.NavStyle.Attached
            "topbar" -> Look.navStyle = Look.NavStyle.TopBar
            "compact" -> { Look.navStyle = Look.NavStyle.Floating; Look.compact = true }
            "floating" -> { Look.navStyle = Look.NavStyle.Floating; Look.compact = false }
        }
        val r = System.getenv("HUEFIN_DEMO_ROUTE") ?: return
        when {
            r == "library" -> Nav.select(Tab.Library)
            r == "movies" -> AppState.scope.launch {
                ShellData.load()
                ShellData.views.firstOrNull { it.collectionType == "movies" }?.let { openLibrary(it) } ?: Nav.select(Tab.Library)
            }
            r == "live" -> Nav.select(Tab.Live)
            r == "search" -> Look.searchOpen = true
            r == "settings" -> Nav.push(Route.Settings)
            r.startsWith("item:") -> Nav.push(Route.Item(r.removePrefix("item:")))
            r.startsWith("path:") -> Nav.push(Route.Path(r.removePrefix("path:")))
        }
    }
}
