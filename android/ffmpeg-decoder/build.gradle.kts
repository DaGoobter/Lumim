// Media3's FFmpeg audio decoder (Apache-2.0), built from source against an LGPL FFmpeg. Run ./prepare.sh first.
plugins {
    id("com.android.library")
}

android {
    namespace = "androidx.media3.decoder.ffmpeg"
    compileSdk = 36
    // Use the same NDK that prepare.sh built FFmpeg with.
    System.getenv("ANDROID_NDK_HOME")?.let { File(it, "source.properties") }?.takeIf { it.exists() }?.let { f ->
        ndkVersion = f.readLines().first { it.startsWith("Pkg.Revision") }.substringAfter("=").trim()
    }

    defaultConfig {
        minSdk = 26
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
        consumerProguardFiles("proguard-rules.txt")
    }
    externalNativeBuild {
        cmake { path = file("src/main/jni/CMakeLists.txt") }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("androidx.media3:media3-decoder:1.5.1")
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.annotation:annotation:1.6.0")
    compileOnly("org.checkerframework:checker-qual:3.13.0")
    compileOnly("org.jetbrains.kotlin:kotlin-annotations-jvm:1.9.0")
}
