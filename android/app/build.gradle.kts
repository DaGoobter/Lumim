plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

android {
    namespace = "com.huefin.app"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.huefin.app"
        minSdk = 26
        targetSdk = 35
        versionCode = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()
        versionName = (System.getenv("HUEFIN_VERSION") ?: rootDir.resolve("../VERSION").readText().trim())   // set by CI from scripts/version.sh
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64") }   // phones and 64-bit TV boxes, 32-bit TVs (many Hisense, Chromecast...), Android on a PC
    }

    signingConfigs {
        // Sideload key: lets each new build install over the last one. A Play Store release would use its own upload key.
        create("sideload") {
            storeFile = file("../signing/huefin-sideload.jks")
            storePassword = "yct-FRH5Uakq84irYElYqO3f"
            keyAlias = "huefin"
            keyPassword = "yct-FRH5Uakq84irYElYqO3f"
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("sideload")
        }
        debug {
            signingConfig = signingConfigs.getByName("sideload")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true; buildConfig = true }
    packaging {
        resources { excludes += "/META-INF/{AL2.0,LGPL2.1}" }
        jniLibs { useLegacyPackaging = true; pickFirsts += "**/libc++_shared.so" }
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.material3:material3-adaptive-navigation-suite:1.3.1")
    implementation("androidx.compose.material3:material3-window-size-class:1.3.1")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-process:2.8.7")
    implementation("androidx.navigation:navigation-compose:2.8.5")
    implementation("androidx.window:window:1.3.0")
    implementation("androidx.palette:palette-ktx:1.0.0")
    implementation("androidx.work:work-runtime-ktx:2.10.0")

    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.5.1")
    implementation("androidx.media3:media3-ui:1.5.1")
    implementation("androidx.media3:media3-session:1.5.1")
    implementation("androidx.media3:media3-datasource-okhttp:1.5.1")
    implementation("androidx.media3:media3-cast:1.5.1")
    implementation("com.google.android.gms:play-services-cast-framework:22.0.0")
    implementation("androidx.mediarouter:mediarouter:1.7.0")
    implementation("androidx.appcompat:appcompat:1.7.0")
    // The Huefin Engine: mpv 0.41 + FFmpeg + libplacebo (Dolby Vision reshaping, HDR tone mapping). Same code as
    // dev.jdtech.mpv:libmpv:1.0.0 (whose published build is GPL), rebuilt without GPL parts (LGPL) by
    // engine/build-libmpv-lgpl.sh; CI builds it and puts it at engine/libmpv-lgpl.aar.
    implementation(files("../engine/libmpv-lgpl.aar"))
    // TrueHD, DTS and friends for Android's own player, so DV/HDR files with that audio stay in true DV/HDR.
    // Media3's own FFmpeg extension built against an LGPL FFmpeg (ffmpeg-decoder/prepare.sh).
    implementation(project(":ffmpeg-decoder"))

    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("io.coil-kt:coil-compose:2.7.0")
}
