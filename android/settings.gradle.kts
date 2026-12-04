pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "Huefin"
include(":app")
include(":ffmpeg-decoder")   // Media3 FFmpeg audio decoder, LGPL build (run ffmpeg-decoder/prepare.sh first)
