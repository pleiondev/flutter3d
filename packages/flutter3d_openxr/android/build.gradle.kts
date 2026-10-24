// The Android side of the OpenXR package: the activity, handed to the shim.
//
// OpenXR on Android needs the Java VM and the current activity before an
// instance can be made (`xrInitializeLoaderKHR`,
// `XrInstanceCreateInfoAndroidKHR`), and Dart has neither. This project
// hands both to the C shim the build hook compiles, and nothing else: every
// OpenXR call is made from the shim, where the Dart side's tests reach the
// logic around it.
//
// Shaped after `flutter create -t plugin` on the pinned SDK: **the Kotlin
// plugin is not applied here.** Flutter 3.47 supplies Kotlin to plugins itself
// and warns about plugins that apply it again.
group = "dev.flutter3d.openxr"
version = "0.1.0"

buildscript {
    val kotlinVersion = "2.4.0"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.1.0")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "dev.flutter3d.openxr"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        // Flutter's own floor, so a phone app that also ships a headset
        // mode is not raised by this plugin; every headset runs Android 10
        // or later, which is what the loader's broker needs.
        minSdk = 24
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}
