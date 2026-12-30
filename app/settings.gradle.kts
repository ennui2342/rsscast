pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement {
    repositories {
        // Google's mirror of Maven Central, for the 200 MB Android jar the tests need: Central itself limits how often it will send that.
        exclusiveContent {
            forRepository { maven("https://maven-central.storage-download.googleapis.com/maven2/") }
            filter { includeModule("org.robolectric", "android-all-instrumented") }
        }
        google(); mavenCentral()
    }
}
rootProject.name = "rsscast"
