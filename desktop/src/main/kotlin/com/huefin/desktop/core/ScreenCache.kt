package com.huefin.desktop.core

import com.huefin.desktop.HuefinApp
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.KSerializer

/**
 * Saved copies of screens (Home, a show's page) so they appear instantly next time — even right after launching —
 * then refresh quietly from the server.
 */
object ScreenCache {
    private val memory = ConcurrentHashMap<String, String>()
    private val dir: File by lazy { File(HuefinApp.instance.cacheDir, "screens").apply { mkdirs() } }
    private fun file(key: String) = File(dir, key.map { if (it.isLetterOrDigit()) it else '_' }.joinToString("") + ".json")

    fun <T> load(key: String, serializer: KSerializer<T>): T? = runCatching {
        val text = memory[key] ?: file(key).takeIf { it.exists() }?.readText() ?: return null
        JellyfinJson.decodeFromString(serializer, text)
    }.getOrNull()

    fun <T> save(key: String, value: T, serializer: KSerializer<T>) {
        val text = runCatching { JellyfinJson.encodeToString(serializer, value) }.getOrNull() ?: return
        memory[key] = text
        Thread { runCatching { file(key).writeText(text) } }.apply { isDaemon = true }.start()
    }

    /** Full item details seen this session, so going back to a page (or opening it again) is instant. */
    val items = ConcurrentHashMap<String, BaseItem>()
}
