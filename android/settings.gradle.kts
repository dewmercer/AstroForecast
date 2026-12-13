// android/settings.gradle.kts
//
// Purpose:
//   The Gradle settings: plugin and dependency repositories and the app, core and viewmodels modules.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

// Where Gradle plugins come from.
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

// Where libraries come from; modules may not add their own repositories.
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

// Settings plugins.
plugins {
    // Downloads the JDK 21 toolchain into ~/.gradle/jdks when it is not installed.
    id("org.gradle.toolchains.foojay-resolver-convention") version "1.0.0"
}

// The project and its modules.
rootProject.name = "AstroForecast"
include(":core", ":viewmodels", ":app")
