plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

android {
    namespace = "adventist.study.hub"
    compileSdk = 35  // Align with stable Android 15 for desugaring reliability
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_11  // Upgrade for persistent errors
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = "11"
    }

    defaultConfig {
        applicationId = "adventist.study.hub"
        minSdk = 21  // Keep as-is, but consider 23 if issues persist
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true  // Safety net for desugaring on minSdk 21
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")  // Latest compatible version
    implementation("androidx.window:window:1.0.0")  // Prevent crashes on Android 12L+
    implementation("androidx.window:window-java:1.0.0")
}