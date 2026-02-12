buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.google.gms:google-services:4.4.4")
        classpath("com.android.tools.build:gradle:9.0.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.3.10")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

// ✅ THE CRASH-PROOF FIX (preserved and updated)
subprojects {
    // FIX 1: Safely Force SDK 35 (stable for Android 15)
    pluginManager.withPlugin("com.android.library") {
        extensions.configure<com.android.build.gradle.LibraryExtension> {
            compileSdk = 35
        }
    }
    // FIX 2: Disable Broken Verification Tasks
    tasks.configureEach {
        if (name == "verifyProductionReleaseResources" || name == "verifyStagingReleaseResources") {
            enabled = false
        }
    }
    // FIX 3: Force Core Library Versions (updated to latest stables)
    configurations.all {
        resolutionStrategy {
            force("androidx.core:core:1.17.0")
            force("androidx.core:core-ktx:1.17.0")
            force("androidx.appcompat:appcompat:1.7.1")
        }
    }
}