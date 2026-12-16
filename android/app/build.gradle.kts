import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.piyushjaiswal.moneytracker"
    // androidx.core 1.19 needs 37.
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Needed by flutter_local_notifications (scheduled bill reminders).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.piyushjaiswal.moneytracker"
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release signing from android/key.properties (never committed).
    val keyProps = Properties()
    val keyFile = rootProject.file("key.properties")
    if (keyFile.exists()) keyFile.inputStream().use { keyProps.load(it) }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = if (keyFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
        }
    }
}

// Store-build guard. Flutter passes --dart-define values here, base64-encoded.
//  - An app bundle (.aab, the Play Store format) must never be a personal build:
//    PERSONAL_PRO would unlock Pro for everyone.
//  - A release build that isn't personal must not carry the owner's data
//    (assets/seed/my_data.json is packed into every build while it exists).
val dartDefines: List<String> =
    (project.findProperty("dart-defines") as String?)
        ?.split(",")
        ?.filter { it.isNotBlank() }
        ?.map { String(Base64.getDecoder().decode(it)) }
        ?: emptyList()
val personalBuild = dartDefines.contains("PERSONAL_PRO=true")
val personalSeed = rootProject.file("../assets/seed/my_data.json")

gradle.taskGraph.whenReady {
    val names = allTasks.map { it.name }
    // What was asked for (flutter build appbundle asks for bundleRelease), not
    // every internal step: an APK build also runs bundle*Release* steps.
    val requested = gradle.startParameter.taskNames.map { it.substringAfterLast(":") }
    if (personalBuild && requested.any { it.startsWith("bundle") }) {
        throw GradleException(
            "This is a personal build (PERSONAL_PRO=true). App bundles are for the Play Store: " +
                "build the store copy with tool/build_store.sh.",
        )
    }
    if (!personalBuild && personalSeed.exists() && names.any { it.endsWith("Release") }) {
        throw GradleException(
            "assets/seed/my_data.json is your personal data and would be packed into this build. " +
                "Build the store copy with tool/build_store.sh, which leaves it out.",
        )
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
