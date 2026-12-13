// android/core/build.gradle.kts
//
// Purpose:
//   The core module's build: the pure-JVM port of the Kit, its dependencies and test fixtures.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

// Plain Kotlin/JVM with serialization: no Android.
plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

// Builds with JDK 21.
kotlin {
    jvmToolchain(21)
}

// Serialization and coroutines; JUnit 5 for the tests.
dependencies {
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.core)
    testImplementation(platform(libs.junit.bom))
    testImplementation(libs.junit.jupiter)
    testImplementation(libs.kotlinx.coroutines.test)
    testRuntimeOnly(libs.junit.platform.launcher)
}

// JUnit 5, with the shared parity and decoding fixtures.
tasks.test {
    useJUnitPlatform()
    // The Swift Kit's recorded parity outputs, shared with the Windows port (windows/Parity).
    systemProperty("parity.dir", rootProject.file("../windows/Parity").absolutePath)
    // The Kit's decoding fixtures (Open-Meteo responses), shared with the Windows tests.
    systemProperty("fixtures.dir", rootProject.file("../AstroForecastKit/Tests/AstroForecastKitTests/Fixtures").absolutePath)
    testLogging { events("failed"); exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
}
