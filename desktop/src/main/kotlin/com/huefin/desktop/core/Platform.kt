package com.huefin.desktop.core

/** Which computer Huefin is running on (the same app is built for Windows and Linux). */
object Platform {
    val isLinux: Boolean = System.getProperty("os.name").orEmpty().lowercase().contains("linux")
    /** "Windows" or "Linux", for text people see and the name the server shows. */
    val name: String = if (isLinux) "Linux" else "Windows"
    /** The app's name as the server and other apps see it ("Huefin for Windows", "Huefin for Linux"). */
    val clientName: String = "Huefin for $name"
}
