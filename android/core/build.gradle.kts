plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

kotlin {
    jvmToolchain(21)
}

dependencies {
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.core)
    testImplementation(platform(libs.junit.bom))
    testImplementation(libs.junit.jupiter)
    testImplementation(libs.kotlinx.coroutines.test)
    testRuntimeOnly(libs.junit.platform.launcher)
}

tasks.test {
    useJUnitPlatform()
    // The Swift Kit's recorded parity outputs, shared with the Windows port (windows/Parity).
    systemProperty("parity.dir", rootProject.file("../windows/Parity").absolutePath)
    // The Kit's decoding fixtures (Open-Meteo responses), shared with the Windows tests.
    systemProperty("fixtures.dir", rootProject.file("../AstroForecastKit/Tests/AstroForecastKitTests/Fixtures").absolutePath)
    testLogging { events("failed"); exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
}
