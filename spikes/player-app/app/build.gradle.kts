plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
    namespace = "org.ecafe.rsscast"
    compileSdk = 35
    buildToolsVersion = "34.0.0"
    defaultConfig { applicationId = "org.ecafe.rsscast.spike"; minSdk = 28; targetSdk = 34; versionCode = 2; versionName = "0.2.0" }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    signingConfigs { getByName("debug") { storeFile = rootProject.file("spike.keystore"); storePassword = "android"; keyAlias = "spike"; keyPassword = "android" } }
}
dependencies {
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-session:1.5.1")
    implementation("androidx.recyclerview:recyclerview:1.3.2")
}

android.testOptions.unitTests.isIncludeAndroidResources = true
dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.14.1")
}

// Android itself, for the tests, from a local copy: Maven Central refuses it if every run asks (README).
android.testOptions.unitTests.all {
    it.systemProperty("robolectric.offline", "true")
    it.systemProperty("robolectric.dependency.dir", rootProject.file("work/robolectric").path)
}
