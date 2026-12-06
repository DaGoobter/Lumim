package com.huefin.desktop.ui

import com.huefin.desktop.core.AppState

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
        val r = System.getenv("HUEFIN_DEMO_ROUTE") ?: return
        when {
            r == "library" -> Nav.select(Tab.Library)
            r == "live" -> Nav.select(Tab.Live)
            r == "search" -> Nav.select(Tab.Search)
            r == "settings" -> Nav.push(Route.Settings)
            r.startsWith("item:") -> Nav.push(Route.Item(r.removePrefix("item:")))
            r.startsWith("path:") -> Nav.push(Route.Path(r.removePrefix("path:")))
        }
    }
}
