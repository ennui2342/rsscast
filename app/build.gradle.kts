plugins {
    id("com.android.application") version "8.7.3"
    id("org.jetbrains.kotlin.android") version "2.0.21"
}

// 1.YYYYMMDD.RUN, like the server and the worker. Android compares only the code: the run number.
val release = System.getenv("RSSCAST_VERSION") ?: "0.0.1"
val keystore: String? = System.getenv("RSSCAST_KEYSTORE")

android {
    namespace = "org.ecafe.rsscast"
    compileSdk = 35
    buildToolsVersion = "34.0.0"
    defaultConfig {
        applicationId = "org.ecafe.rsscast"
        minSdk = 31
        targetSdk = 34
        versionName = release
        versionCode = release.substringAfterLast('.').toInt()
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    signingConfigs {
        if (keystore != null) create("release") {
            storeFile = file(keystore)
            storePassword = System.getenv("RSSCAST_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("RSSCAST_KEY_ALIAS") ?: "rsscast"
            keyPassword = System.getenv("RSSCAST_KEY_PASSWORD") ?: System.getenv("RSSCAST_KEYSTORE_PASSWORD")
        }
    }
    buildTypes {
        // Installs beside the released app instead of clashing with its key.
        debug { applicationIdSuffix = ".debug" }
        release { signingConfig = signingConfigs.findByName("release") }
    }
    testOptions.unitTests.isIncludeAndroidResources = true
}

// Android itself, for the tests. Fetched by Gradle, which keeps it, because Maven Central refuses
// Robolectric when every run asks again.
// The tests run on 14; Robolectric uses 15's resources. Two versions, so two configurations.
val robolectricAndroid = listOf("14-robolectric-10818077-i7", "15-robolectric-12650502-i7").map {
    configurations.detachedConfiguration(dependencies.create("org.robolectric:android-all-instrumented:$it")).apply { isTransitive = false }
}
val robolectricJars by tasks.registering(Sync::class) { from(robolectricAndroid); into(layout.buildDirectory.dir("robolectric")) }

dependencies {
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-session:1.5.1")
    implementation("androidx.recyclerview:recyclerview:1.3.2")
    implementation("androidx.work:work-runtime:2.10.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.14.1")
    testImplementation("androidx.work:work-testing:2.10.0")
}

tasks.withType<Test>().configureEach {
    dependsOn(robolectricJars)
    maxHeapSize = "1g"
    systemProperty("robolectric.offline", "true")
    systemProperty("robolectric.dependency.dir", layout.buildDirectory.dir("robolectric").get().asFile.path)
    testLogging { events("failed", "skipped"); exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
}
