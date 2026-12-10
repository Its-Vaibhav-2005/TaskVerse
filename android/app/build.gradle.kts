import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeys = Properties().apply {
    val source = rootProject.file("key.properties")
    if (source.exists()) source.inputStream().use { load(it) }
}
val hasReleaseKey = !releaseKeys.getProperty("storeFile").isNullOrBlank()
// Explicit opt-in for direct-download test APKs; production builds still require a release key.
val testSigning = System.getenv("TRACKVERSE_TEST_SIGNING") == "1"

android {
    namespace = "app.trackverse.trackverse"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.trackverse.trackverse"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(releaseKeys.getProperty("storeFile"))
                storePassword = releaseKeys.getProperty("storePassword")
                keyAlias = releaseKeys.getProperty("keyAlias")
                keyPassword = releaseKeys.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            signingConfig = if (testSigning) signingConfigs.getByName("debug") else if (hasReleaseKey) signingConfigs.getByName("release") else null
        }
    }
}

gradle.taskGraph.whenReady {
    if (testSigning && allTasks.any { it.name == "bundleRelease" }) {
        throw GradleException("Test signing is only allowed for APK distribution, never Play bundles.")
    }
    if (!hasReleaseKey && !testSigning && allTasks.any { it.name == "assembleRelease" || it.name == "bundleRelease" }) {
        throw GradleException("Release signing is not configured. Create android/key.properties; see docs/android.md. Use --debug for local testing.")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
