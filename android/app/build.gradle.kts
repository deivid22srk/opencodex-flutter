plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.deivid22srk.opencodex"
    // compileSdk is independent from targetSdk: plugins like
    // flutter_local_notifications / androidx.core 1.19 require SDK 37.
    // targetSdk stays 28 (see defaultConfig below, decision D1).
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Required by flutter_local_notifications (AAR metadata).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    dependencies {
        coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    }

    defaultConfig {
        applicationId = "com.deivid22srk.opencodex"
        // OpenCodex Flutter mirrors the documented decision D1 of the original
        // project: Android >= 29 blocks execve() on app-writable directories
        // for apps targeting >= 29 (W^X). The runtime downloads the official
        // Codex binary + proot into filesDir and execs them, so targetSdk is
        // pinned to 28 on purpose. See docs/architecture.md.
        minSdk = 26
        targetSdk = 28
        // Note: do NOT set ndk.abiFilters here — `flutter build apk
        // --split-per-abi` already produces an arm64-v8a APK, and a universal
        // APK with all ABIs stays installable on any device.
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Signed with debug keys by default so the APK is installable.
            // CI may inject a real keystore via GitHub Secrets (see workflow).
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    lint {
        // targetSdk 28 is a deliberate, documented decision (W^X policy).
        abortOnError = false
        disable += setOf("ExpiredTargetSdkVersion", "OldTargetApi", "GradleDeprecated")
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
