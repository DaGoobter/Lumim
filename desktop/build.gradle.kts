import org.jetbrains.compose.desktop.application.dsl.TargetFormat

plugins {
    kotlin("jvm") version "2.1.0"
    kotlin("plugin.compose") version "2.1.0"
    kotlin("plugin.serialization") version "2.1.0"
    id("org.jetbrains.compose") version "1.7.3"
}

val appVersion = (System.getenv("HUEFIN_VERSION") ?: rootDir.resolve("../VERSION").readText().trim())   // set by CI from scripts/version.sh

dependencies {
    implementation(compose.desktop.currentOs)
    implementation(compose.material3)
    implementation(compose.materialIconsExtended)
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-swing:1.9.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("io.coil-kt.coil3:coil-compose:3.0.4")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.0.4")
    implementation("net.java.dev.jna:jna:5.14.0")   // calls libmpv (Apache-2.0 / LGPL-2.1 dual licence; used under Apache-2.0)
    implementation("org.apache.pdfbox:pdfbox:3.0.3")
}

kotlin { jvmToolchain(17) }

tasks.register("writeVersion") {
    val out = layout.buildDirectory.file("generated/version/huefin-version.txt")
    outputs.file(out)
    doLast { out.get().asFile.apply { parentFile.mkdirs(); writeText(appVersion) } }
}
sourceSets.main { resources.srcDir(layout.buildDirectory.dir("generated/version")) }
tasks.named("processResources") { dependsOn("writeVersion") }

// Third-party licence texts and notices, also put loose in the installed app folder (app/resources/licenses).
val copyLicenses by tasks.registering(Copy::class) {
    from("src/main/resources/licenses")
    from("THIRD-PARTY-NOTICES.md")
    into(layout.projectDirectory.dir("appres/common/licenses"))
}
tasks.matching { it.name == "prepareAppResources" }.configureEach { dependsOn(copyLicenses) }

compose.desktop {
    application {
        mainClass = "com.huefin.desktop.MainKt"
        jvmArgs += listOf("-Dsun.java2d.uiScale.enabled=true")
        nativeDistributions {
            targetFormats(TargetFormat.Msi, TargetFormat.Exe, TargetFormat.Deb, TargetFormat.Rpm)
            // libmpv (LGPL build, video and music), fetched by the build, ships inside the app (appres/windows/mpv).
            // The open-source licence texts go in too (appres/common/licenses, copied by copyLicenses).
            appResourcesRootDir.set(project.layout.projectDirectory.dir("appres"))
            packageName = "Huefin"
            packageVersion = appVersion
            description = "Huefin for Jellyfin"
            vendor = "Huefin"
            modules("java.prefs", "java.net.http", "jdk.unsupported", "java.naming")
            windows {
                menu = true
                menuGroup = "Huefin"
                shortcut = true
                perUserInstall = true
                dirChooser = false
                upgradeUuid = "6b0f2c1e-5a8d-4c2e-9b7a-1f3e8d2c4a71"
                // The installer's own number must always go up. Builds were 0.4.<run> (up to 0.4.41) before the
                // shared version, so it uses 1.<minor>.<patch> (always higher); people still see appVersion.
                appVersion.split(".").let { (_, minor, patch) -> "1.$minor.$patch" }.also {
                    msiPackageVersion = it; exePackageVersion = it
                }
                iconFile.set(project.file("src/main/resources/huefin.ico"))
            }
            // Linux (.deb for Ubuntu/Debian/Mint/Pop!_OS, .rpm for Fedora/openSUSE). Video and music use the system's
            // libmpv (the mpv package), which the app asks for by name; nothing GPL ships inside Huefin itself.
            linux {
                packageName = "huefin"
                menuGroup = "AudioVideo"
                appCategory = "AudioVideo"
                shortcut = true
                debMaintainer = "huefin@users.noreply.github.com"
                iconFile.set(project.file("src/main/resources/huefin.png"))
            }
        }
    }
}
