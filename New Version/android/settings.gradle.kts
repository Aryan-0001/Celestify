import groovy.json.JsonSlurper

pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

// Without Flutter's plugin metadata, Gradle can otherwise build a plausible
// APK that silently omits native file picking and observer persistence.
val flutterPluginMetadata = file("../.flutter-plugins-dependencies")
check(flutterPluginMetadata.isFile) {
    "Run flutter pub get before building Android. Dart pub get alone does not register Flutter plugins."
}
val pluginGroups = (JsonSlurper().parse(flutterPluginMetadata) as? Map<*, *>)?.get("plugins")
    as? Map<*, *>
val androidPlugins = (pluginGroups?.get("android") as? List<*>).orEmpty()
    .mapNotNull { (it as? Map<*, *>)?.get("name") as? String }
val requiredPlugins = setOf("android_file_picker", "jni", "shared_preferences_android")
check(androidPlugins.containsAll(requiredPlugins)) {
    "Android plugin metadata is incomplete. Run flutter pub get before rebuilding."
}

include(":app")
