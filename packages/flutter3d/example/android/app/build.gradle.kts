plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// **Which of Impeller's two Android backends draws, from the command line.**
// The engine reads `io.flutter.embedding.android.ImpellerBackend` from the
// manifest; this fills it from a Gradle property, so one checkout runs the
// conformance harness through Vulkan and through OpenGL ES without an edit:
//
//     flutter run -d emulator-5554 -t lib/conformance_main.dart \
//       --android-project-arg=impellerBackend=opengles
//
// `tool/conformance.sh --android` in flutter3d_impeller is what passes it.
// Vulkan when nothing is said, which is the engine's own preference.
val impellerBackend: String =
    (project.findProperty("impellerBackend") as String?) ?: "vulkan"
require(impellerBackend == "vulkan" || impellerBackend == "opengles") {
    "impellerBackend is vulkan or opengles, not $impellerBackend"
}

android {
    namespace = "dev.flutter3d.example"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.flutter3d.example"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["impellerBackend"] = impellerBackend
    }

    buildTypes {
        // The engine's demo and its harnesses, never published: the debug key
        // signs every build.
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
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
