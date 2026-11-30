import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// Fixed signing ("assinatura fixa").
// Every artifact — debug or release, local or CI — is signed with the same
// key committed at android/app/opencodex-release.jks, so any update installs
// over any previous build without uninstalling (and the fingerprint is stable:
// E5:51:91:B5:35:AD:BA:8A:8A:52:B5:3C:92:70:D8:E0:3C:E2:BE:BE:AB:EE:29:48:38:78:DB:4A:CF:6D:A8:A5).
// The keystore is intentionally public/documented (alias `opencodex`, store
// and key password `opencodex-fixed-key`): reproducibility beats secrecy for
// this personal project. To switch to a private key later, create a local
// android/key.properties (gitignored) — it takes precedence — or set the
// KEYSTORE_BASE64 / KEYSTORE_PASSWORD / KEY_ALIAS / KEY_PASSWORD Actions
// secrets (the workflow already overrides the final APKs when provided).
// ---------------------------------------------------------------------------
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { stream -> load(stream) }
}
// Gradle's file() resolves against this module's dir (android/app/), where
// the committed keystore lives.
val fixedKeystoreFile = file(
    keystoreProperties.getProperty("storeFile") ?: "opencodex-release.jks",
)
val fixedKeystorePassword =
    keystoreProperties.getProperty("storePassword") ?: "opencodex-fixed-key"
val fixedKeyAlias = keystoreProperties.getProperty("keyAlias") ?: "opencodex"
val fixedKeyPassword =
    keystoreProperties.getProperty("keyPassword") ?: "opencodex-fixed-key"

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

    signingConfigs {
        create("release") {
            storeFile = fixedKeystoreFile
            storePassword = fixedKeystorePassword
            keyAlias = fixedKeyAlias
            keyPassword = fixedKeyPassword
        }
    }

    buildTypes {
        // Debug also signs with the fixed key so local test builds can be
        // installed over release builds (and vice versa).
        debug {
            signingConfig = signingConfigs.getByName("release")
        }
        release {
            // Fixed signature: the committed keystore guarantees the same
            // fingerprint on every machine and in CI (no ephemeral debug key).
            signingConfig = signingConfigs.getByName("release")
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
