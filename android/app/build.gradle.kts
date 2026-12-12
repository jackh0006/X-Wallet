plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.jackh0006.xwallet"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    defaultConfig {
        applicationId = "com.jackh0006.xwallet"
        // Android 8.0 (API 26) supports devices such as the Huawei Y9 2019
        // while retaining modern platform encryption and TLS capabilities.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // ABIs are selected by the build command: the release script builds
        // one arm64-v8a APK and one universal APK. When
        // ORG_GRADLE_PROJECT_xwalletAbi is set, restrict every native library
        // (including plugin libraries) to that ABI.
        val requestedAbi = project.findProperty("xwalletAbi") as String?
        if (requestedAbi != null && requestedAbi.isNotBlank()) {
            ndk {
                abiFilters.clear()
                abiFilters.add(requestedAbi)
            }
        }
    }

    buildTypes {
        release {
            // Signed with apksigner (v3) by scripts/build-apk.sh; debug keys here
            // keep `flutter run --release` working during development.
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // On-device QR decoding for the Send form. This library opens a local
    // camera activity and decodes frames with ZXing; it does not upload the
    // camera image or contact a server.
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
}

flutter {
    source = "../.."
}
