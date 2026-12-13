// android/app/src/main/kotlin/org/davemercer/astroforecast/app/Credits.kt
//
// Purpose:
//   The third-party libraries and data sources credited in the About screen and the README.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

package org.davemercer.astroforecast.app

/**
 * A third-party library or data source, credited in the About screen and the README.
 *
 * @property name The library's or data source's name.
 * @property owner Who holds the copyright.
 * @property license The licence's name.
 * @property url The project's web page.
 * @property modules The "group:module" prefixes of the libraries this credit covers (empty for data).
 */
data class Credit(
    val name: String,
    val owner: String,
    val license: String,
    val url: String,
    /** The "group:module" prefixes of the libraries this credit covers (empty for data). */
    val modules: List<String> = emptyList(),
)

/**
 * What the app ships and uses. CreditsTest fails when the release APK gains a library no credit covers, so this
 * list stays complete.
 */
object Credits {
    /** The Apache licence's name. */
    private const val APACHE = "Apache License 2.0"

    /** The libraries the app ships. */
    val libraries: List<Credit> = listOf(
        Credit("Kotlin standard library", "JetBrains s.r.o. and Kotlin contributors", APACHE,
            "https://github.com/JetBrains/kotlin", listOf("org.jetbrains.kotlin:")),
        Credit("kotlinx.coroutines", "JetBrains s.r.o. and contributors", APACHE,
            "https://github.com/Kotlin/kotlinx.coroutines", listOf("org.jetbrains.kotlinx:kotlinx-coroutines")),
        Credit("kotlinx.serialization", "JetBrains s.r.o. and contributors", APACHE,
            "https://github.com/Kotlin/kotlinx.serialization", listOf("org.jetbrains.kotlinx:kotlinx-serialization")),
        Credit("JetBrains Java Annotations", "JetBrains s.r.o.", APACHE,
            "https://github.com/JetBrains/java-annotations", listOf("org.jetbrains:annotations")),
        Credit("Jetpack Compose (UI, Foundation, Material 3)", "The Android Open Source Project", APACHE,
            "https://developer.android.com/jetpack/compose", listOf("androidx.compose.")),
        Credit("AndroidX (Core, Activity, Lifecycle, WorkManager, Glance and their support libraries)",
            "The Android Open Source Project", APACHE, "https://developer.android.com/jetpack/androidx", listOf("androidx.")),
        Credit("Guava ListenableFuture", "Google LLC", APACHE,
            "https://github.com/google/guava", listOf("com.google.guava:listenablefuture")),
        Credit("JSpecify annotations", "The JSpecify Authors", APACHE,
            "https://jspecify.dev", listOf("org.jspecify:")),
    )

    /** The data and algorithms, as in the Apple app's About. */
    val data: List<Credit> = listOf(
        Credit("Weather data by Open-Meteo.com", "Open-Meteo", "CC BY 4.0", "https://open-meteo.com/"),
        Credit("Air quality: Copernicus Atmosphere Monitoring Service, via the Open-Meteo Air Quality API",
            "European Union, Copernicus", "Copernicus licence", "https://atmosphere.copernicus.eu/"),
        Credit("Place search: Open-Meteo Geocoding API, based on GeoNames", "GeoNames", "CC BY 4.0", "https://www.geonames.org/"),
        Credit("Astronomical Algorithms (Sun and Moon positions)", "Jean Meeus", "Algorithms from the book",
            "https://www.willbell.com/math/mc1.htm"),
    )

    /**
     * The credit for a "group:module" dependency, or null. The most specific prefix wins.
     *
     * @param module The dependency, as "group:module".
     * @return The credit, or null when none covers it.
     */
    fun creditFor(module: String): Credit? =
        libraries.flatMap { credit -> credit.modules.filter { module.startsWith(it) }.map { it to credit } }
            .maxByOrNull { it.first.length }?.second
}
