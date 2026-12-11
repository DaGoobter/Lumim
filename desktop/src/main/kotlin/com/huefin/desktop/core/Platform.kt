package com.huefin.desktop.core

/** Which computer Huefin is running on. The same app is built for Windows and Linux. */
object Platform {
    private val os = System.getProperty("os.name").orEmpty().lowercase()
    val isWindows = os.startsWith("windows")
    val isLinux = os.contains("linux")
    val isMac = os.contains("mac")
    /** "Windows" / "Linux" / "macOS", as shown in the app and sent to the server. */
    val name = when { isWindows -> "Windows"; isMac -> "macOS"; isLinux -> "Linux"; else -> "Desktop" }
    /** What the app is called on this system ("Huefin for Windows", "Huefin for Linux"). */
    val appName = "Huefin for $name"
}
