group = "dev.yamabiko.core"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "dev.yamabiko.core"

    compileSdk = 34

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // The Go core, bound with `gomobile bind -target=android`. Compiled
    // against here but NOT packaged by the plugin (a library module cannot
    // carry a local .aar into its own AAR); the application module pulls the
    // same file in as an `implementation` dependency so it lands in the APK.
    compileOnly(files("libs/yamabiko.aar"))
    // FileProvider, for handing a downloaded APK to the system installer.
    implementation("androidx.core:core:1.13.1")
}