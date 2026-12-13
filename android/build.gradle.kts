// android/build.gradle.kts
//
// Purpose:
//   The root Gradle build: the plugins the modules use and the task that generates the string
//   resources from the String Catalogs.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

plugins {
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.kotlin.serialization) apply false
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.compose) apply false
}

// String resources come from the String Catalogs (scripts/xcstrings-to-android.py); the app's preBuild depends on
// this. The generated res/values*/strings.xml and res/xml/locales_config.xml are git-ignored.
tasks.register<Exec>("generateStrings") {
    val repo = rootDir.parentFile
    workingDir = repo
    inputs.files(
        File(repo, "AstroForecast/Localizable.xcstrings"),
        File(repo, "android/Strings/Android.xcstrings"),
        File(repo, "scripts/xcstrings-to-android.py"),
    )
    inputs.dir(File(repo, "android/viewmodels/src/main/kotlin"))
    inputs.dir(File(repo, "android/app/src/main/kotlin"))
    outputs.dir(File(repo, "android/app/src/main/res/values"))
    commandLine(
        "python3", "scripts/xcstrings-to-android.py",
        "--out", "android/app/src/main/res",
        "--check-sources", "android",
        "AstroForecast/Localizable.xcstrings", "android/Strings/Android.xcstrings",
    )
}
