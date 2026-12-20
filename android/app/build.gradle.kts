// android/app/build.gradle.kts
//
// Purpose:
//   The Android app module's build: SDK levels, release signing, dependencies, the dependency list the
//   credits test checks, and the releaseApk task.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import java.util.Properties

// The Android app: Compose screens, location, the evening alert (WorkManager) and Home Screen widgets (Glance).
// The engine and screen logic live in :core and :viewmodels. `./gradlew :app:assembleDebug` builds a debug APK in
// app/build/outputs/apk/debug/.
plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

/**
 * Release signing from android/keystore.properties (git-ignored; keys storeFile, storePassword, keyAlias,
 * keyPassword; storeFile absolute or relative to android/). Debug builds don't need it; a release build without it
 * stops with an error rather than shipping an APK signed with a throwaway key.
 */
val releaseKeystore: Properties? = rootProject.file("keystore.properties").takeIf { it.exists() }
    ?.let { file -> Properties().apply { file.inputStream().use { load(it) } } }

/**
 * The lightpollutionmap.info API key, from the LIGHTPOLLUTION_API_KEY environment variable (CI) or else the
 * git-ignored AstroForecast/Config/LightPollution.local.xcconfig that the Apple builds read. Empty when neither has
 * one: the app then skips automatic Bortle lookups. The key is never printed or committed.
 */
val lightPollutionKey: String = System.getenv("LIGHTPOLLUTION_API_KEY")?.trim().orEmpty().ifEmpty {
    rootProject.file("../AstroForecast/Config/LightPollution.local.xcconfig").takeIf { it.exists() }
        ?.readLines()
        ?.firstNotNullOfOrNull { Regex("""^\s*LIGHTPOLLUTION_API_KEY\s*=\s*(\S+)""").find(it)?.groupValues?.get(1) }
        .orEmpty()
}

// SDK levels, the app id and version, release signing and the build types.
android {
    namespace = "org.davemercer.astroforecast.app"
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    defaultConfig {
        applicationId = "org.davemercer.astroforecast.android"
        minSdk = 26
        targetSdk = 37
        versionCode = 3
        // Matches MARKETING_VERSION in project.yml.
        versionName = "1.2.0"
        buildConfigField("String", "LIGHT_POLLUTION_API_KEY", "\"$lightPollutionKey\"")
    }

    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = rootProject.file(releaseKeystore.getProperty("storeFile"))
                storePassword = releaseKeystore.getProperty("storePassword")
                keyAlias = releaseKeystore.getProperty("keyAlias")
                keyPassword = releaseKeystore.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
        unitTests.all { it.useJUnitPlatform() }
    }
}

// Builds with JDK 21.
kotlin {
    jvmToolchain(21)
}

// Every library the release APK ships, as "group:module" lines, for CreditsTest: a new dependency without a credit
// in the About screen fails the tests.
val dependencyList = tasks.register("dependencyList") {
    val artifacts = configurations.named("releaseRuntimeClasspath").map { configuration ->
        configuration.incoming.artifacts.artifacts.mapNotNull {
            (it.id.componentIdentifier as? org.gradle.api.artifacts.component.ModuleComponentIdentifier)?.let { id -> "${id.group}:${id.module}" }
        }.toSortedSet()
    }
    val output = layout.buildDirectory.file("generated/deps.txt")
    outputs.file(output)
    outputs.upToDateWhen { false }
    doLast { output.get().asFile.apply { parentFile.mkdirs() }.writeText(artifacts.get().joinToString("\n") + "\n") }
}
// The unit tests read the dependency list (CreditsTest).
tasks.withType<Test>().configureEach { dependsOn(dependencyList) }

// A release build needs the signing keys.
tasks.matching { it.name == "packageRelease" }.configureEach {
    doFirst {
        if (releaseKeystore == null) {
            throw GradleException("android/keystore.properties is missing: it names the release key (storeFile, storePassword, keyAlias, keyPassword).")
        }
    }
}

// A release build without the lightpollutionmap.info key would silently skip automatic Bortle lookups.
tasks.matching { it.name == "packageRelease" }.configureEach {
    doFirst {
        if (lightPollutionKey.isEmpty()) {
            throw GradleException(
                "No lightpollutionmap.info API key: set LIGHTPOLLUTION_API_KEY, or create " +
                    "AstroForecast/Config/LightPollution.local.xcconfig with the line LIGHTPOLLUTION_API_KEY = <your key>.",
            )
        }
    }
}

// `./gradlew :app:releaseApk`: the signed release APK as build/dist/AstroForecast-<version>.apk, for GitHub Releases.
tasks.register<Copy>("releaseApk") {
    dependsOn("assembleRelease")
    from(layout.buildDirectory.file("outputs/apk/release/app-release.apk"))
    into(layout.buildDirectory.dir("dist"))
    rename { "AstroForecast-${android.defaultConfig.versionName}.apk" }
}

// The string resources are generated from the String Catalogs before every build.
tasks.named("preBuild") { dependsOn(rootProject.tasks.named("generateStrings")) }

// The app's libraries: the core and viewmodels modules, Compose, WorkManager and Glance.
dependencies {
    implementation(project(":viewmodels"))
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons)
    debugImplementation(libs.compose.ui.tooling)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.androidx.work.runtime)
    implementation(libs.androidx.glance.appwidget)
    implementation(libs.androidx.glance.material3)

    testImplementation(platform(libs.junit.bom))
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.platform.launcher)
}
