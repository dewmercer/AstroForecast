// The Android app: Compose screens, location, the evening alert (WorkManager) and Home Screen widgets (Glance).
// The engine and screen logic live in :core and :viewmodels. `./gradlew :app:assembleDebug` builds a debug APK in
// app/build/outputs/apk/debug/.
plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "org.davemercer.astroforecast.app"
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    defaultConfig {
        applicationId = "org.davemercer.astroforecast.android"
        minSdk = 26
        targetSdk = 37
        versionCode = 1
        // Matches MARKETING_VERSION in project.yml.
        versionName = "1.0"
    }

    buildTypes {
        release {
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
tasks.withType<Test>().configureEach { dependsOn(dependencyList) }

// The string resources are generated from the String Catalogs before every build.
tasks.named("preBuild") { dependsOn(rootProject.tasks.named("generateStrings")) }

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
