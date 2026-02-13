import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

android {
    namespace = "adventist.study.hub"
    compileSdk = 36 
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        // ✅ Culprit Fix: Must be VERSION_11 to match Kotlin
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    // ✅ RECOMMENDED: Standard nesting for Kotlin 2.0+
    kotlinOptions {
        jvmTarget = "11"
    }

    // OR if you prefer the compilerOptions DSL:
    // compilerOptions {
    //    jvmTarget.set(JvmTarget.JVM_11)
    // }

    defaultConfig {
        applicationId = "adventist.study.hub"
        // ✅ CHANGE: Hardcode to 21 for better compatibility with modern desugaring
        minSdk = flutter.minSdkVersion 
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true 
        
        missingDimensionStrategy("default", "production")
    }

    buildTypes {
        getByName("release") {
            // Note: For actual Play Store releases, you'll eventually 
            // change this to your release signing config.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.window:window:1.3.0")
    implementation("androidx.window:window-java:1.3.0")
}
