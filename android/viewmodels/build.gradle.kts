// android/viewmodels/build.gradle.kts
//
// Purpose:
//   The viewmodels module's build: the pure-JVM screen logic, its dependencies and tests.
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

// The core module, serialization and coroutines; JUnit 5 for the tests.
dependencies {
    api(project(":core"))
    implementation(libs.kotlinx.serialization.json)
    api(libs.kotlinx.coroutines.core)
    testImplementation(platform(libs.junit.bom))
    testImplementation(libs.junit.jupiter)
    testImplementation(libs.kotlinx.coroutines.test)
    testRuntimeOnly(libs.junit.platform.launcher)
}

// JUnit 5, with the shared decoding fixtures.
tasks.test {
    useJUnitPlatform()
    systemProperty("fixtures.dir", rootProject.file("../AstroForecastKit/Tests/AstroForecastKitTests/Fixtures").absolutePath)
    testLogging { events("failed"); exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
}
